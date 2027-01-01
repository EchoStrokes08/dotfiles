#!/usr/bin/env python3
"""Orion Doctor: diagnóstico integral y auto-auditoría de solo lectura (< 3 s).

Chequeos:
  1. hyprctl configerrors
  2. Symlinks rotos en ~/.config, ~/.local/bin y dotfiles (ignora Singleton* de Electron)
  3. Servicios systemd --user y systemd en estado failed
  4. Procesos huérfanos de scripts *_estudio.py
  5. Salud básica del disco raíz (/) y presión de RAM
  6. Consistencia de atajos (atajos.lua -> shell.qml IPC y docs/atajos.md con 15 ★)
  7. Actualizaciones pendientes (solo lectura rápida sin red)

Uso:
  orion_doctor.py          Informe legible en terminal
  orion_doctor.py --json   Salida JSON para Quickshell (Doctor.qml)
"""
from __future__ import annotations

import ctypes
import json
import os
import re
import shutil
import signal
import subprocess
import sys
import time
from pathlib import Path

PR_SET_PDEATHSIG = 1
HOME = Path.home()
DOTFILES = HOME / "dotfiles"
SHELL_QML = DOTFILES / "quickshell/.config/quickshell/shell.qml"
ATAJOS_LUA = DOTFILES / "hypr/.config/hypr/modulos/atajos.lua"
ATAJOS_MD = DOTFILES / "docs/atajos.md"
SINGLETON_LOCKS = ("SingletonCookie", "SingletonLock", "SingletonSocket")


def _set_pdeathsig() -> None:
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
    except OSError:
        pass


def _run(cmd: list[str], timeout: float = 1.8) -> tuple[int, str, str]:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        return r.returncode, r.stdout or "", r.stderr or ""
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 1, "", str(exc)


def _check(cid: str, nombre: str, estado: str, resumen: str, detalle: str = "", accion: str = "") -> dict:
    return {
        "id": cid,
        "nombre": nombre,
        "estado": estado,  # OK | Aviso | Crítico
        "resumen": resumen,
        "detalle": detalle,
        "accion_sugerida": accion,
    }


def check_hyprland() -> dict:
    if not shutil.which("hyprctl"):
        return _check("hyprland", "Configuración Hyprland", "Aviso", "hyprctl no disponible", "", "Verificar sesión Wayland/Hyprland.")
    rc, out, err = _run(["hyprctl", "configerrors"], timeout=1.5)
    txt = (out or "").strip()
    if rc != 0:
        return _check("hyprland", "Configuración Hyprland", "Aviso", "No se pudo consultar hyprctl", (err or "").strip(), "Ejecutar hyprctl configerrors en tu sesión.")
    if txt:
        lineas = [l for l in txt.splitlines() if l.strip()]
        return _check("hyprland", "Configuración Hyprland", "Crítico", f"{len(lineas)} error(es) de configuración", txt[:400], "Revisar módulos Lua y ejecutar hyprctl reload.")
    return _check("hyprland", "Configuración Hyprland", "OK", "Sin errores de configuración", "")


def check_symlinks(roots: list[Path] | None = None) -> dict:
    carpetas = roots if roots is not None else [HOME / ".config", HOME / ".local/bin", DOTFILES]
    rotos: list[str] = []
    for base in carpetas:
        if not base.exists():
            continue
        max_depth = 2 if base != DOTFILES else 3
        base_parts = len(base.parts)
        for root, dirs, files in os.walk(base):
            cur = Path(root)
            if ".git" in dirs:
                dirs.remove(".git")
            if len(cur.parts) - base_parts >= max_depth:
                dirs[:] = []
            for nombre in (*dirs, *files):
                if nombre in SINGLETON_LOCKS:
                    continue
                p = cur / nombre
                if p.is_symlink() and not p.exists():
                    rotos.append(str(p))
                    if len(rotos) >= 20:
                        break
            if len(rotos) >= 20:
                break
    if rotos:
        return _check("symlinks", "Symlinks de dotfiles", "Aviso", f"{len(rotos)} enlace(s) roto(s)", "\n".join(rotos[:10]), "Eliminar o reparar con stow / ln -sfn.")
    return _check("symlinks", "Symlinks de dotfiles", "OK", "Sin enlaces simbólicos rotos", "")


def check_systemd() -> dict:
    if not shutil.which("systemctl"):
        return _check("systemd", "Servicios systemd", "Aviso", "systemctl no disponible")
    fallos: list[str] = []
    for args, tag in ((["systemctl", "--user", "--failed", "--no-legend", "--plain"], "user"), (["systemctl", "--failed", "--no-legend", "--plain"], "system")):
        rc, out, _ = _run(args, timeout=1.5)
        if rc == 0:
            for l in out.splitlines():
                if l.strip():
                    fallos.append(f"[{tag}] {l.split()[0]}")
    if fallos:
        return _check("systemd", "Servicios systemd", "Crítico", f"{len(fallos)} servicio(s) fallido(s)", ", ".join(fallos[:8]), "Abrir Estudio de Sistema › Servicios (SUPER+CTRL+E) para ver logs.")
    return _check("systemd", "Servicios systemd", "OK", "0 servicios fallidos (usuario y sistema)", "")


def check_huerfanos() -> dict:
    rc, out, _ = _run(["ps", "-eo", "pid,args", "--no-headers"], timeout=1.5)
    if rc != 0:
        return _check("huerfanos", "Procesos de estudios", "Aviso", "No se pudo consultar ps")
    encontrados: list[str] = []
    mi_pid = os.getpid()
    for l in out.splitlines():
        parts = l.strip().split(None, 1)
        if len(parts) < 2:
            continue
        try:
            pid = int(parts[0])
        except ValueError:
            continue
        if pid == mi_pid:
            continue
        cmd = parts[1]
        if re.search(r"python3?\s+.*_(?:estudio)\.py\b", cmd):
            encontrados.append(f"PID {pid}: {cmd[:80]}")
    if encontrados:
        return _check("huerfanos", "Procesos de estudios", "Aviso", f"{len(encontrados)} script(s) *_estudio.py activo(s)", "\n".join(encontrados[:6]), "Normal si un panel está abierto; si todos están cerrados, revisa el proceso.")
    return _check("huerfanos", "Procesos de estudios", "OK", "0 procesos huérfanos de estudios", "")


def check_disco_y_ram() -> dict:
    try:
        st = os.statvfs("/")
        total_d = st.f_blocks * st.f_frsize
        libre_d = st.f_bavail * st.f_frsize
        usado_d = max(0, total_d - st.f_bfree * st.f_frsize)
        pct_d = round((usado_d / total_d) * 100.0, 1) if total_d > 0 else 0.0
    except OSError:
        pct_d = 0.0
        libre_d = 0

    pct_r = 0.0
    try:
        vals = {}
        for l in Path("/proc/meminfo").read_text(encoding="utf-8", errors="ignore").splitlines():
            if ":" in l:
                k, v = l.split(":", 1)
                m = re.match(r"\s*(\d+)", v)
                if m:
                    vals[k.strip()] = int(m.group(1))
        mt = vals.get("MemTotal", 0)
        ma = vals.get("MemAvailable", vals.get("MemFree", 0))
        if mt > 0:
            pct_r = round(((mt - ma) / mt) * 100.0, 1)
    except OSError:
        pass

    estado = "OK"
    if pct_d >= 90 or pct_r >= 95:
        estado = "Crítico"
    elif pct_d >= 80 or pct_r >= 85:
        estado = "Aviso"

    accion = ""
    if pct_d >= 80:
        accion = "Abrir Estudio de Almacenamiento (SUPER+CTRL+A) para limpiar cachés."
    elif pct_r >= 85:
        accion = "Abrir Estudio de Sistema (SUPER+CTRL+E) para revisar procesos."
    return _check(
        "recursos", "Disco y memoria", estado,
        f"Disco /: {pct_d}% ({libre_d / 1e9:.1f} GB libres) · RAM: {pct_r}%",
        "", accion,
    )


def check_consistencia_atajos(shell_path: Path = SHELL_QML, atajos_lua: Path = ATAJOS_LUA, atajos_md: Path = ATAJOS_MD) -> dict:
    if not (shell_path.exists() and atajos_lua.exists() and atajos_md.exists()):
        return _check("atajos", "Consistencia de atajos", "Aviso", "No se encontraron todos los archivos de configuración")
    shell_txt = shell_path.read_text(encoding="utf-8", errors="ignore")
    lua_txt = atajos_lua.read_text(encoding="utf-8", errors="ignore")
    md_txt = atajos_md.read_text(encoding="utf-8", errors="ignore")

    targets: set[str] = set(re.findall(r'target:\s*"([^"]+)"', shell_txt))
    qs_dir = shell_path.parent
    for qml_file in qs_dir.glob("*.qml"):
        try:
            targets.update(re.findall(r'target:\s*"([^"]+)"', qml_file.read_text(encoding="utf-8", errors="ignore")))
        except OSError:
            continue
    invocados = set(re.findall(r"qs ipc call\s+(\w+)", lua_txt))
    faltan_ipc = sorted(t for t in invocados if t not in targets)

    estrellas = len(re.findall(r"^\| ★ `", md_txt, re.M))
    ctrl_lua = set(re.findall(r'CTRL \+ ([A-Z])"', lua_txt))
    faltan_doc = sorted(k for k in ctrl_lua if f"SUPER+CTRL+{k}" not in md_txt)

    problemas = []
    if faltan_ipc:
        problemas.append(f"IPC faltantes en shell.qml: {', '.join(faltan_ipc)}")
    if estrellas != 15:
        problemas.append(f"docs/atajos.md tiene {estrellas} atajos ★ (se esperan 15)")
    if faltan_doc:
        problemas.append(f"Sin documentar en atajos.md: {', '.join('SUPER+CTRL+' + k for k in faltan_doc)}")

    if problemas:
        return _check("atajos", "Consistencia de atajos", "Aviso", "; ".join(problemas), "", "Sincronizar atajos.lua, shell.qml y docs/atajos.md.")
    return _check("atajos", "Consistencia de atajos", "OK", f"{len(invocados)} IPC validados · {estrellas} esenciales ★", "")


def check_paquetes() -> dict:
    if shutil.which("pacman"):
        rc, out, _ = _run(["pacman", "-Qu"], timeout=1.5)
        if rc == 0:
            n = len([l for l in out.splitlines() if l.strip()])
            if n >= 50:
                return _check("paquetes", "Actualizaciones (local)", "Aviso", f"{n} paquete(s) pendiente(s) en sync db", "", "Ejecutar actualizaciones.sh instalar cuando te convenga.")
            return _check("paquetes", "Actualizaciones (local)", "OK", f"{n} paquete(s) pendiente(s)", "")
        return _check("paquetes", "Actualizaciones (local)", "OK", "Sistema al día según base local", "")
    return _check("paquetes", "Actualizaciones (local)", "OK", "Sin gestor pacman detectado", "")


def ejecutar_doctor() -> dict:
    t0 = time.monotonic()
    checks = [
        check_hyprland(),
        check_symlinks(),
        check_systemd(),
        check_huerfanos(),
        check_disco_y_ram(),
        check_consistencia_atajos(),
        check_paquetes(),
    ]
    estados = [c["estado"] for c in checks]
    global_estado = "Crítico" if "Crítico" in estados else "Aviso" if "Aviso" in estados else "OK"
    ms = int((time.monotonic() - t0) * 1000)
    return {
        "ok": True,
        "estado": global_estado,
        "duracion_ms": ms,
        "conteo": {
            "ok": estados.count("OK"),
            "aviso": estados.count("Aviso"),
            "critico": estados.count("Crítico"),
        },
        "checks": checks,
        "generado": int(time.time()),
    }


def formatear_terminal(res: dict) -> str:
    use_color = sys.stdout.isatty()
    def _c(code: str, txt: str) -> str:
        return f"\033[{code}m{txt}\033[0m" if use_color else txt

    color_map = {"OK": "32", "Aviso": "33", "Crítico": "31"}
    lineas = [
        f"Orion Doctor — Estado global: {_c(color_map.get(res['estado'], '0'), res['estado'])} ({res['duracion_ms']} ms)",
        "-" * 72,
    ]
    for c in res["checks"]:
        badge = _c(color_map.get(c["estado"], "0"), f"[{c['estado']:7s}]")
        lineas.append(f"{badge} {c['nombre']}: {c['resumen']}")
        if c["detalle"]:
            for dl in c["detalle"].splitlines()[:3]:
                lineas.append(f"          {dl}")
        if c["accion_sugerida"]:
            lineas.append(f"          → {c['accion_sugerida']}")
    return "\n".join(lineas)


def main(argv: list[str]) -> int:
    _set_pdeathsig()
    res = ejecutar_doctor()
    if "--json" in argv:
        print(json.dumps(res, ensure_ascii=False))
    else:
        print(formatear_terminal(res))
    return 0 if res["estado"] != "Crítico" else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
