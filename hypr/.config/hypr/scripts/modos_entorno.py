#!/usr/bin/env python3
"""Orquestador reversible de Modos de Entorno (Normal, Enfoque, Presentación, Batería Extrema).

Guarda una instantánea del estado previo en ~/.local/state/orion-modo-previo.json antes de
salir de «normal», de modo que volver a «normal» restaura exactamente blur, animaciones,
dim_inactive, brillo, perfil de energía, mudo de micrófono, No Molestar y detiene el
inhibidor de suspensión/bloqueo.

Comandos:
  estado                                             JSON con el modo activo y detalles
  activar <normal|enfoque|presentacion|bateria> [--dry-run]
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
MODOS_VALIDOS = ("normal", "enfoque", "presentacion", "bateria")
BRILLO_BATERIA = 45

STATE_DIR = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state"))
MODO_FILE = STATE_DIR / "orion-modo.json"
PREVIO_FILE = STATE_DIR / "orion-modo-previo.json"
RUNTIME_DIR = Path(os.environ.get("XDG_RUNTIME_DIR", f"/run/user/{os.getuid()}"))
INHIBIDOR_PID = RUNTIME_DIR / "orion-modo-inhibidor.pid"


def _set_pdeathsig() -> None:
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
    except OSError:
        pass


def _run(cmd: list[str], timeout: float = 5.0) -> tuple[int, str, str]:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout, check=False)
        return r.returncode, r.stdout or "", r.stderr or ""
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 1, "", str(exc)


def _leer_json(path: Path) -> dict:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError):
        return {}


def _escribir_json(path: Path, data: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    tmp.replace(path)


def _leer_hypr_bool(option: str) -> bool | None:
    if not shutil.which("hyprctl"):
        return None
    rc, out, _ = _run(["hyprctl", "getoption", option], timeout=2.0)
    if rc != 0:
        return None
    m = re.search(r"int:\s*(\d+)", out)
    if m:
        return m.group(1) != "0"
    m_b = re.search(r"bool:\s*(true|false)", out, re.IGNORECASE)
    if m_b:
        return m_b.group(1).lower() == "true"
    return None


def _leer_brillo() -> int | None:
    if not shutil.which("brightnessctl"):
        return None
    rc, out, _ = _run(["brightnessctl", "-m"], timeout=2.0)
    if rc != 0 or "," not in out:
        return None
    try:
        return int(out.split(",")[3].strip().rstrip("%"))
    except (ValueError, IndexError):
        return None


def _leer_perfil() -> str:
    if not shutil.which("powerprofilesctl"):
        return ""
    rc, out, _ = _run(["powerprofilesctl", "get"], timeout=2.0)
    return out.strip() if rc == 0 else ""


def _leer_micro_mute() -> bool | None:
    if not shutil.which("wpctl"):
        return None
    rc, out, _ = _run(["wpctl", "get-volume", "@DEFAULT_AUDIO_SOURCE@"], timeout=2.0)
    if rc != 0:
        return None
    return "[MUTED]" in out


def _leer_dnd() -> bool | None:
    if not shutil.which("qs"):
        return None
    rc, out, _ = _run(["qs", "ipc", "call", "notificaciones", "estado"], timeout=2.0)
    if rc != 0:
        return None
    return out.strip().lower() == "activo"


def capturar_instantanea() -> dict:
    return {
        "perfil": _leer_perfil(),
        "brillo": _leer_brillo(),
        "micro_mute": _leer_micro_mute(),
        "dnd": _leer_dnd(),
        "blur": _leer_hypr_bool("decoration:blur:enabled"),
        "animaciones": _leer_hypr_bool("animations:enabled"),
        "dim_inactive": _leer_hypr_bool("decoration:dim_inactive"),
        "capturado": int(time.time()),
    }


def _top_consumidores(n: int = 3) -> list[dict]:
    rc, out, _ = _run(["ps", "-eo", "pid,pcpu,pmem,rss,comm", "--no-headers", "--sort=-pcpu"], timeout=3.0)
    if rc != 0:
        return []
    res: list[dict] = []
    for line in out.splitlines()[:n]:
        parts = line.split(None, 4)
        if len(parts) < 5:
            continue
        try:
            res.append({
                "pid": int(parts[0]),
                "cpu_pct": float(parts[1]),
                "ram_pct": float(parts[2]),
                "rss_mb": round(int(parts[3]) / 1024.0, 1),
                "comm": parts[4].strip(),
            })
        except ValueError:
            continue
    return res


def _detener_inhibidor(dry_run: bool = False) -> bool:
    if not INHIBIDOR_PID.exists():
        return False
    try:
        pid = int(INHIBIDOR_PID.read_text(encoding="utf-8").strip())
    except (OSError, ValueError):
        INHIBIDOR_PID.unlink(missing_ok=True)
        return False
    if dry_run:
        return True
    try:
        os.kill(pid, signal.SIGTERM)
    except OSError:
        pass
    INHIBIDOR_PID.unlink(missing_ok=True)
    return True


def _iniciar_inhibidor(dry_run: bool = False) -> bool:
    if not shutil.which("systemd-inhibit"):
        return False
    _detener_inhibidor(dry_run=dry_run)
    if dry_run:
        return True
    try:
        INHIBIDOR_PID.parent.mkdir(parents=True, exist_ok=True)
        proc = subprocess.Popen(
            ["systemd-inhibit", "--what=idle:sleep", "--who=Orion Modos", "--why=Modo presentación", "--mode=block", "sleep", "infinity"],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            start_new_session=True,
        )
        INHIBIDOR_PID.write_text(str(proc.pid), encoding="utf-8")
        return True
    except OSError:
        return False


def _ejecutar_cmd(cmd: list[str], dry_run: bool, acciones: list[str], etiqueta: str) -> None:
    if dry_run:
        acciones.append(f"[Simulación] {etiqueta}")
        return
    rc, _, _ = _run(cmd, timeout=3.0)
    if rc == 0:
        acciones.append(etiqueta)


def estado_actual() -> dict:
    data = _leer_json(MODO_FILE)
    if not data or data.get("modo") not in MODOS_VALIDOS:
        return {
            "ok": True,
            "modo": "normal",
            "etiqueta": "Normal",
            "acciones": [],
            "top_consumidores": [],
            "tiene_previo": PREVIO_FILE.exists(),
        }
    data["ok"] = True
    data["tiene_previo"] = PREVIO_FILE.exists()
    return data


def activar_modo(modo: str, dry_run: bool = False) -> dict:
    modo = modo.strip().lower()
    if modo not in MODOS_VALIDOS:
        return {"ok": False, "error": f"Modo desconocido: {modo}. Usa normal, enfoque, presentacion o bateria."}

    actual = estado_actual().get("modo", "normal")
    acciones: list[str] = []
    top: list[dict] = []

    if modo == "normal":
        prev = _leer_json(PREVIO_FILE)
        if _detener_inhibidor(dry_run=dry_run):
            acciones.append("Inhibidor de suspensión detenido")
        if prev:
            if prev.get("perfil") and shutil.which("powerprofilesctl"):
                _ejecutar_cmd(["powerprofilesctl", "set", prev["perfil"]], dry_run, acciones, f"Perfil restaurado ({prev['perfil']})")
            if prev.get("brillo") is not None and shutil.which("brightnessctl"):
                _ejecutar_cmd(["brightnessctl", "set", f"{int(prev['brillo'])}%"], dry_run, acciones, f"Brillo restaurado ({prev['brillo']}%)")
            if prev.get("micro_mute") is not None and shutil.which("wpctl"):
                _ejecutar_cmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "1" if prev["micro_mute"] else "0"], dry_run, acciones, "Micrófono restaurado")
            if prev.get("dnd") is not None and shutil.which("qs"):
                _ejecutar_cmd(["qs", "ipc", "call", "notificaciones", "noMolestarSi" if prev["dnd"] else "noMolestarNo"], dry_run, acciones, "Notificaciones restauradas")
            if prev.get("blur") is not None and shutil.which("hyprctl"):
                _ejecutar_cmd(["hyprctl", "keyword", "decoration:blur:enabled", "true" if prev["blur"] else "false"], dry_run, acciones, "Blur restaurado")
            if prev.get("animaciones") is not None and shutil.which("hyprctl"):
                _ejecutar_cmd(["hyprctl", "keyword", "animations:enabled", "true" if prev["animaciones"] else "false"], dry_run, acciones, "Animaciones restauradas")
            if prev.get("dim_inactive") is not None and shutil.which("hyprctl"):
                _ejecutar_cmd(["hyprctl", "keyword", "decoration:dim_inactive", "true" if prev["dim_inactive"] else "false"], dry_run, acciones, "Atenuación restaurada")
        if not dry_run:
            PREVIO_FILE.unlink(missing_ok=True)
        etiqueta = "Normal"
    else:
        if actual == "normal" and not PREVIO_FILE.exists():
            snap = capturar_instantanea()
            if not dry_run:
                _escribir_json(PREVIO_FILE, snap)
            acciones.append("Instantánea previa guardada")

        if modo != "presentacion":
            _detener_inhibidor(dry_run=dry_run)

        if modo == "enfoque":
            etiqueta = "Enfoque"
            if shutil.which("qs"):
                _ejecutar_cmd(["qs", "ipc", "call", "notificaciones", "pausar", "siempre"], dry_run, acciones, "No Molestar activado")
            if shutil.which("wpctl"):
                _ejecutar_cmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SOURCE@", "1"], dry_run, acciones, "Micrófono silenciado")
            if shutil.which("powerprofilesctl"):
                _ejecutar_cmd(["powerprofilesctl", "set", "balanced"], dry_run, acciones, "Perfil equilibrado")
            if shutil.which("hyprctl"):
                _ejecutar_cmd(["hyprctl", "keyword", "decoration:dim_inactive", "true"], dry_run, acciones, "Ventanas inactivas atenuadas")
        elif modo == "presentacion":
            etiqueta = "Presentación"
            if shutil.which("qs"):
                _ejecutar_cmd(["qs", "ipc", "call", "notificaciones", "pausar", "siempre"], dry_run, acciones, "Notificaciones bloqueadas")
            if _iniciar_inhibidor(dry_run=dry_run):
                acciones.append("Suspensión y bloqueo inhibidos")
            if shutil.which("wpctl"):
                _ejecutar_cmd(["wpctl", "set-mute", "@DEFAULT_AUDIO_SINK@", "0"], dry_run, acciones, "Salida de audio habilitada")
        elif modo == "bateria":
            etiqueta = "Batería"
            brillo = _leer_brillo()
            if shutil.which("brightnessctl") and (brillo is None or brillo > BRILLO_BATERIA):
                _ejecutar_cmd(["brightnessctl", "set", f"{BRILLO_BATERIA}%"], dry_run, acciones, f"Brillo ajustado a {BRILLO_BATERIA}%")
            if shutil.which("powerprofilesctl"):
                _ejecutar_cmd(["powerprofilesctl", "set", "power-saver"], dry_run, acciones, "Perfil ahorro activado")
            if shutil.which("hyprctl"):
                _ejecutar_cmd(["hyprctl", "keyword", "decoration:blur:enabled", "false"], dry_run, acciones, "Blur desactivado temporalmente")
                _ejecutar_cmd(["hyprctl", "keyword", "animations:enabled", "false"], dry_run, acciones, "Animaciones desactivadas temporalmente")
            top = _top_consumidores(3)

    payload = {
        "ok": True,
        "modo": modo,
        "etiqueta": etiqueta,
        "dry_run": dry_run,
        "acciones": acciones,
        "top_consumidores": top,
        "actualizado": int(time.time()),
        "mensaje": f"Modo {etiqueta} {'simulado' if dry_run else 'activado'}.",
    }
    if not dry_run:
        _escribir_json(MODO_FILE, payload)
    return payload


def main(argv: list[str]) -> int:
    _set_pdeathsig()
    if not argv or argv[0] == "estado":
        print(json.dumps(estado_actual(), ensure_ascii=False))
        return 0
    if argv[0] == "activar" and len(argv) >= 2:
        dry_run = "--dry-run" in argv[2:]
        res = activar_modo(argv[1], dry_run=dry_run)
        print(json.dumps(res, ensure_ascii=False))
        return 0 if res.get("ok") else 1
    print(__doc__, file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
