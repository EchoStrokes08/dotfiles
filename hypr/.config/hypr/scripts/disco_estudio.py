#!/usr/bin/env python3
"""Backend modular de almacenamiento para Estudio de Almacenamiento (Disco.qml).

Detecta dinámicamente distro, gestor de archivos, terminal, discos físicos, particiones,
sensores de temperatura sin root, cachés regenerables, herramientas de desarrollo,
snapshots (Btrfs/Snapper/Timeshift) y datos SMART/NVMe.

Comandos:
  resumen                                   JSON rápido (<200 ms): discos, particiones, totales, entorno
  desglose                                  JSON de segmentos para la barra apilada de cabecera
  montar <dev>                              Monta una unidad/partición removible vía udisksctl
  desmontar <dev>                           Desmonta una unidad/partición removible vía udisksctl
  expulsar <dev>                            Desmonta y apaga/expulsa con seguridad un disco removible
  explorar <ruta>                           Análisis jerárquico real sin cruzar FS ni seguir symlinks
  escanear-limpieza                         Escaneo exacto de espacio recuperable en 5 categorías
  limpiar <id1,id2,...> [--dry-run]         Limpieza segura (pkexec agrupado si requiere privilegios)
  salud [--smart-elevado] [--min-mb 100]    Archivos gigantes, snapshots y SMART/NVMe
  duplicados [ruta] [--min-kb 1024]         Búsqueda bajo demanda en 3 fases (tamaño -> parcial -> SHA-256)
  papelera <ruta> [--dry-run]               Envía a la Papelera XDG (gio trash / FreeDesktop)
"""
from __future__ import annotations

import ctypes
import hashlib
import json
import os
import re
import shlex
import shutil
import signal
import stat
import subprocess
import sys
import threading
import time
import urllib.parse
from pathlib import Path

PR_SET_PDEATHSIG = 1

HOME = Path.home()
XDG_CACHE = Path(os.environ.get("XDG_CACHE_HOME", HOME / ".cache"))
XDG_DATA = Path(os.environ.get("XDG_DATA_HOME", HOME / ".local/share"))
TRASH_DIR = XDG_DATA / "Trash"
PROGRAMAS_LUA = HOME / ".config/hypr/modulos/programas.lua"

# Directorios virtuales que nunca se escanean ni se cruzan
FS_EXCLUIDOS = {"/proc", "/sys", "/dev", "/run"}

# Guardrails duros: nunca permitir borrado/papelera sobre estas rutas
RUTAS_PROTEGIDAS_EXACTAS = {
    "/", "/boot", "/boot/efi", "/etc", "/usr", "/bin", "/sbin",
    "/lib", "/lib64", "/var", "/proc", "/sys", "/dev", "/run",
    "/opt", "/root", "/srv", "/home", "/tmp",
}
PREFIJOS_SISTEMA_PROHIBIDOS = (
    "/boot", "/etc", "/usr", "/bin", "/sbin", "/lib", "/lib64",
    "/var", "/proc", "/sys", "/dev", "/opt", "/root", "/srv",
)

# Montajes críticos del sistema que jamás se desmontan ni expulsan
MONTAJES_CRITICOS = {"/", "/boot", "/boot/efi", "/home", "/usr", "/var", "/etc"}

# Cachés y carpetas de estado/navegadores que NUNCA se limpian automáticamente
CACHE_INTOCABLES = {
    "ms-playwright",
    "whisper",
    "brujula",
    "cliphist",
    "quickshell",
    "opera-gx",
    "mozilla",
    "chromium",
    "google-chrome",
    "BraveSoftware",
    "vivaldi",
    "antigravity",
    "orion-pizarra",
}

# Lista blanca estricta de subcarpetas regenerables dentro de ~/.cache
CACHE_APPS_SEGURA = (
    "mesa_shader_cache",
    "mesa_shader_cache_sf",
    "radv_builtin_shaders",
    "fontconfig",
    "winetricks",
    "KDE",
    "kwin",
    "discover",
    "systemsettings",
    "flatpak",
)

DEV_RE = re.compile(r"^/dev/[A-Za-z0-9_-]+$")
CHUNK_PARCIAL = 8192
CHUNK_FULL = 65536
MIN_DISCO_AVISO = 80.0
MIN_DISCO_PELIGRO = 90.0

_CANCEL = threading.Event()
_PROC_LOCK = threading.Lock()
_ACTIVE_PROCS: set[subprocess.Popen] = set()


def _set_pdeathsig() -> None:
    """Termina el subproceso automáticamente si Quickshell muere."""
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
    except OSError:
        pass


def _handle_signal(signum, _frame) -> None:
    _CANCEL.set()
    with _PROC_LOCK:
        procs = list(_ACTIVE_PROCS)
    for p in procs:
        try:
            p.terminate()
        except OSError:
            pass
    for p in procs:
        try:
            p.wait(timeout=0.3)
        except (OSError, subprocess.TimeoutExpired):
            try:
                p.kill()
            except OSError:
                pass
    raise SystemExit(128 + signum)


def _install_signal_handlers() -> None:
    for sig in (signal.SIGTERM, signal.SIGINT):
        try:
            signal.signal(sig, _handle_signal)
        except (ValueError, OSError):
            pass


def _run(
    cmd: list[str],
    timeout: float = 10.0,
    env_c: bool = True,
    input_text: str | None = None,
) -> tuple[int, str, str]:
    if _CANCEL.is_set():
        return 143, "", "Cancelado"
    env = None
    if env_c:
        env = os.environ.copy()
        env["LC_ALL"] = "C"
        env["LANG"] = "C"
    proc = None
    try:
        proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE if input_text is not None else subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        with _PROC_LOCK:
            _ACTIVE_PROCS.add(proc)
        out, err = proc.communicate(input=input_text, timeout=timeout)
        return proc.returncode, out or "", err or ""
    except subprocess.TimeoutExpired:
        if proc is not None:
            try:
                proc.kill()
                proc.communicate(timeout=1.0)
            except (OSError, subprocess.TimeoutExpired):
                pass
        return 124, "", "Tiempo agotado"
    except OSError as exc:
        return 127, "", str(exc)
    finally:
        if proc is not None:
            with _PROC_LOCK:
                _ACTIVE_PROCS.discard(proc)


def _emit(payload: dict, code: int = 0) -> int:
    print(json.dumps(payload, ensure_ascii=False), flush=True)
    return code


def _leer_os_release() -> dict[str, str]:
    info: dict[str, str] = {}
    try:
        for line in Path("/etc/os-release").read_text(encoding="utf-8", errors="ignore").splitlines():
            if "=" not in line or line.lstrip().startswith("#"):
                continue
            k, v = line.split("=", 1)
            info[k.strip()] = v.strip().strip('"').strip("'")
    except OSError:
        pass
    return info


def _leer_programas_lua() -> dict[str, str]:
    res: dict[str, str] = {}
    if not PROGRAMAS_LUA.is_file():
        return res
    try:
        txt = PROGRAMAS_LUA.read_text(encoding="utf-8", errors="ignore")
    except OSError:
        return res
    for clave in ("terminal", "fileManager"):
        m = re.search(rf'\b{clave}\s*=\s*"([^"]+)"', txt)
        if m:
            res[clave] = m.group(1)
    return res


def _detectar_fm(lua_progs: dict[str, str]) -> str:
    cand = lua_progs.get("fileManager", "")
    if cand and shutil.which(cand):
        return cand
    rc, out, _ = _run(["xdg-mime", "query", "default", "inode/directory"], timeout=2.0)
    if rc == 0 and out.strip():
        desktop = out.strip().lower()
        for nombre in ("thunar", "dolphin", "nautilus", "pcmanfm", "nemo"):
            if nombre in desktop and shutil.which(nombre):
                return nombre
    for nombre in ("thunar", "dolphin", "nautilus", "pcmanfm", "nemo", "xdg-open"):
        if shutil.which(nombre):
            return nombre
    return "xdg-open"


def _detectar_terminal(lua_progs: dict[str, str]) -> str:
    cand = lua_progs.get("terminal", "")
    if cand and shutil.which(cand):
        return cand
    for nombre in ("kitty", "foot", "alacritty", "wezterm", "ghostty"):
        if shutil.which(nombre):
            return nombre
    return ""


def _leer_user_dirs(home: Path) -> dict[str, Path]:
    dirs: dict[str, Path] = {}
    cfg = home / ".config/user-dirs.dirs"
    if not cfg.is_file():
        return dirs
    try:
        for line in cfg.read_text(encoding="utf-8", errors="ignore").splitlines():
            m = re.match(r'^(XDG_[A-Z]+_DIR)="(.+)"\s*$', line.strip())
            if not m:
                continue
            val = m.group(2).replace("$HOME", str(home))
            dirs[m.group(1)] = Path(val)
    except OSError:
        pass
    return dirs


def _accesos_rapidos(home: Path | None = None, cache: Path | None = None) -> list[dict]:
    base = home or HOME
    cache_dir = cache or XDG_CACHE
    udirs = _leer_user_dirs(base)
    candidatos = [
        ("Inicio", base, "home"),
        ("Sistema", Path("/"), "root"),
        ("Descargas", udirs.get("XDG_DOWNLOAD_DIR", base / "Downloads"), "downloads"),
        ("Cachés", cache_dir, "cache"),
        ("Documentos", udirs.get("XDG_DOCUMENTS_DIR", base / "Documents"), "docs"),
    ]
    for proy in (base / "proyectos", udirs.get("XDG_PROJECTS_DIR", base / "Projects"), base / "Projects"):
        if proy.exists() and proy.is_dir():
            candidatos.append(("Proyectos", proy, "projects"))
            break
    vistos: set[str] = set()
    res: list[dict] = []
    for nombre, ruta, kind in candidatos:
        s = str(ruta)
        if s in vistos or not ruta.exists():
            continue
        vistos.add(s)
        res.append({"nombre": nombre, "ruta": s, "kind": kind})
    return res


def detectar_entorno() -> dict:
    os_rel = _leer_os_release()
    lua_progs = _leer_programas_lua()
    herramientas = {
        k: bool(shutil.which(k))
        for k in (
            "udisksctl", "gio", "pkexec", "smartctl", "nvme",
            "pacman", "paccache", "yay", "paru", "flatpak", "apt", "dnf",
            "journalctl", "npm", "pnpm", "yarn", "pip", "uv", "cargo", "go",
            "docker", "podman", "btrfs", "snapper", "timeshift", "wl-copy",
        )
    }
    return {
        "distro": os_rel.get("PRETTY_NAME") or os_rel.get("NAME") or "Linux",
        "distro_id": os_rel.get("ID") or "linux",
        "home": str(HOME),
        "gestor_archivos": _detectar_fm(lua_progs),
        "terminal": _detectar_terminal(lua_progs),
        "herramientas": herramientas,
        "accesos_rapidos": _accesos_rapidos(),
    }


def _es_dentro_de(ruta: Path, base: Path) -> bool:
    try:
        ruta.relative_to(base)
        return True
    except ValueError:
        return False


def _usuario_actual() -> str:
    return os.environ.get("USER") or HOME.name


def es_ruta_protegida(
    ruta: str | Path,
    home: Path | None = None,
    allow_roots: list[Path] | None = None,
) -> tuple[bool, str]:
    """Evalúa guardrails duros sobre una ruta antes de cualquier operación destructiva."""
    if not str(ruta).strip():
        return True, "Ruta vacía."
    raw = str(ruta)
    p = Path(raw).expanduser()
    # Bloquear symlinks directos si resuelven a rutas protegidas o al propio $HOME
    p_res = p.resolve(strict=False)
    home_res = (home or HOME).resolve(strict=False)
    media_root = Path(f"/run/media/{_usuario_actual()}").resolve(strict=False)

    s_res = str(p_res)
    if s_res in RUTAS_PROTEGIDAS_EXACTAS:
        return True, f"Ruta crítica del sistema protegida: {s_res}"
    if p_res == home_res:
        return True, "La raíz de tu carpeta personal ($HOME) está protegida."
    if _es_dentro_de(home_res, p_res):
        return True, f"La ruta contiene tu carpeta personal y está protegida: {s_res}"

    if allow_roots:
        for ar in allow_roots:
            ar_res = ar.resolve(strict=False)
            if p_res == ar_res:
                return True, "La raíz permitida está protegida."
            if _es_dentro_de(p_res, ar_res):
                return False, ""
        return True, "La ruta está fuera de los directorios permitidos."

    # Permitir /run/media/<usuario>/... únicamente si está estrictamente dentro del punto de montaje
    if _es_dentro_de(p_res, media_root) and p_res != media_root:
        rel = p_res.relative_to(media_root)
        if len(rel.parts) >= 2:
            return False, ""
        return True, "No se puede eliminar la raíz de un disco externo."

    if s_res.startswith("/run/") or s_res == "/run":
        return True, "Los archivos de ejecución en /run están protegidos."

    for pref in PREFIJOS_SISTEMA_PROHIBIDOS:
        if s_res == pref or s_res.startswith(pref + "/"):
            return True, f"Ruta del sistema protegida ({pref}): {s_res}"

    # Exigir que sea descendiente estricto de $HOME (si no entró por /run/media)
    if not _es_dentro_de(p_res, home_res):
        return True, "Solo se permite operar sobre archivos dentro de tu carpeta personal o medios removibles."

    return False, ""


def _trash_fallback_xdg(ruta: Path, trash_dir: Path | None = None) -> Path:
    """Fallback estándar FreeDesktop XDG Trash cuando gio no está disponible."""
    tdir = trash_dir or TRASH_DIR
    files_dir = tdir / "files"
    info_dir = tdir / "info"
    files_dir.mkdir(parents=True, exist_ok=True)
    info_dir.mkdir(parents=True, exist_ok=True)

    nombre = ruta.name
    stem = ruta.stem if not ruta.is_dir() else ruta.name
    suffix = ruta.suffix if not ruta.is_dir() else ""
    destino = files_dir / nombre
    idx = 2
    while destino.exists() or destino.is_symlink():
        destino = files_dir / f"{stem}.{idx}{suffix}"
        idx += 1

    trashinfo = info_dir / f"{destino.name}.trashinfo"
    quoted = urllib.parse.quote(str(ruta), safe="/")
    fecha = time.strftime("%Y-%m-%dT%H:%M:%S")
    trashinfo.write_text(
        f"[Trash Info]\nPath={quoted}\nDeletionDate={fecha}\n",
        encoding="utf-8",
    )
    try:
        shutil.move(str(ruta), str(destino))
    except Exception:
        trashinfo.unlink(missing_ok=True)
        raise
    return destino


def mover_a_papelera(
    ruta: str | Path,
    dry_run: bool = False,
    home: Path | None = None,
    allow_roots: list[Path] | None = None,
    trash_dir: Path | None = None,
) -> dict:
    """Envía un archivo o carpeta a la Papelera XDG (nunca rm -rf)."""
    protegida, motivo = es_ruta_protegida(ruta, home=home, allow_roots=allow_roots)
    if protegida:
        return {"ok": False, "protegida": True, "error": motivo}

    p_orig = Path(ruta).expanduser()
    if not os.path.lexists(p_orig):
        return {"ok": False, "error": f"No existe: {p_orig}"}

    p_abs = p_orig.absolute() if p_orig.is_symlink() else p_orig.resolve(strict=False)
    if dry_run:
        return {
            "ok": True,
            "dry_run": True,
            "ruta": str(p_abs),
            "mensaje": f"[Simulación] «{p_abs.name}» se movería a la Papelera.",
        }

    if shutil.which("gio"):
        rc, out, err = _run(["gio", "trash", "--", str(p_abs)], timeout=30.0)
        if rc == 0:
            return {
                "ok": True,
                "ruta": str(p_abs),
                "mensaje": f"«{p_abs.name}» enviado a la Papelera.",
            }
        # Solo caer a fallback si gio no pudo mover por alguna razón no crítica de entorno
        msg_err = (err or out).strip()
        if "Operation not supported" not in msg_err and "no such" not in msg_err.lower():
            return {"ok": False, "error": msg_err or "No se pudo mover a la Papelera."}

    try:
        _trash_fallback_xdg(p_abs, trash_dir=trash_dir)
    except OSError as exc:
        return {"ok": False, "error": f"No se pudo mover a la Papelera: {exc}"}
    return {
        "ok": True,
        "ruta": str(p_abs),
        "mensaje": f"«{p_abs.name}» enviado a la Papelera.",
    }


def _nivel_alerta(pct: float) -> str:
    if pct >= MIN_DISCO_PELIGRO:
        return "peligro"
    if pct >= MIN_DISCO_AVISO:
        return "aviso"
    return "normal"


def _statvfs_uso(punto: str) -> tuple[int, int, int] | None:
    try:
        st = os.statvfs(punto)
    except OSError:
        return None
    total = st.f_blocks * st.f_frsize
    if total <= 0:
        return None
    libre = st.f_bavail * st.f_frsize
    usado = max(0, total - (st.f_bfree * st.f_frsize))
    return total, usado, libre


def _leer_txt(p: Path) -> str:
    try:
        return p.read_text(encoding="utf-8", errors="ignore").strip()
    except OSError:
        return ""


def leer_temperaturas_disco(dev_name: str, sys_root: Path = Path("/sys")) -> dict:
    """Lee temperaturas NVMe/disco sin root desde /sys/class/block/<dev>/device/hwmon*."""
    candidatos_hwmon: list[Path] = []
    block_hw = sys_root / "class/block" / dev_name / "device/hwmon"
    if block_hw.is_dir():
        candidatos_hwmon.extend(sorted(p for p in block_hw.iterdir() if p.is_dir()))
    # Soporte para nvme0n1 -> /sys/class/block/nvme0n1/device/hwmon*
    dev_dir = sys_root / "class/block" / dev_name / "device"
    if dev_dir.is_dir():
        for p in sorted(dev_dir.glob("hwmon*")):
            if p.is_dir() and p not in candidatos_hwmon:
                candidatos_hwmon.append(p)
    # Fallback genérico: /sys/class/hwmon/hwmon* solo si el device symlink apunta a este dev
    if not candidatos_hwmon and dev_name.startswith("nvme"):
        ctrl = re.sub(r"n\d+$", "", dev_name)
        ctrl_hw = sys_root / "class/nvme" / ctrl
        if ctrl_hw.is_dir():
            for p in sorted(ctrl_hw.glob("hwmon*")):
                if p.is_dir():
                    candidatos_hwmon.append(p)

    sensores: list[dict] = []
    for hw in candidatos_hwmon:
        for t_in in sorted(hw.glob("temp*_input")):
            raw = _leer_txt(t_in)
            if not raw or not raw.lstrip("-").isdigit():
                continue
            temp_c = round(int(raw) / 1000.0, 1)
            if temp_c < -20 or temp_c > 200:
                continue
            prefix = t_in.name.replace("_input", "")
            label = _leer_txt(hw / f"{prefix}_label") or prefix
            raw_max = _leer_txt(hw / f"{prefix}_max")
            raw_crit = _leer_txt(hw / f"{prefix}_crit")
            max_c = round(int(raw_max) / 1000.0, 1) if raw_max.isdigit() and int(raw_max) < 200000 else None
            crit_c = round(int(raw_crit) / 1000.0, 1) if raw_crit.isdigit() and int(raw_crit) < 200000 else None
            sensores.append({
                "label": label,
                "temp_c": temp_c,
                "max_c": max_c,
                "crit_c": crit_c,
            })

    if not sensores:
        return {"temperatura_c": None, "temp_max_c": None, "temp_crit_c": None, "sensores": []}
    primario = next((s for s in sensores if s["label"].lower() == "composite"), sensores[0])
    return {
        "temperatura_c": primario["temp_c"],
        "temp_max_c": primario["max_c"],
        "temp_crit_c": primario["crit_c"],
        "sensores": sensores,
    }


def _es_disco_virtual(dev: dict) -> bool:
    nombre = str(dev.get("name") or "")
    return nombre.startswith(("zram", "loop", "ram", "sr", "fd")) or dev.get("type") == "loop"


def _etiqueta_bus(dev: dict) -> str:
    tran = str(dev.get("tran") or "").lower()
    nombre = str(dev.get("name") or "").lower()
    if tran == "nvme" or nombre.startswith("nvme"):
        return "NVMe"
    if tran == "usb":
        return "USB"
    if tran == "sata":
        return "SATA"
    if tran == "mmc":
        return "SD/MMC"
    if dev.get("rm"):
        return "Removible"
    return "Disco"


def _es_rotacional(dev_name: str, sys_root: Path = Path("/sys")) -> bool | None:
    val = _leer_txt(sys_root / "block" / dev_name / "queue/rotational")
    if val == "1":
        return True
    if val == "0":
        return False
    return None


def _lsblk_data() -> list[dict]:
    rc, out, _ = _run([
        "lsblk", "-J", "-b", "-o",
        "NAME,KNAME,PATH,SIZE,TYPE,FSTYPE,MOUNTPOINT,MOUNTPOINTS,LABEL,UUID,"
        "MODEL,TRAN,RM,RO,HOTPLUG,STATE,VENDOR,FSUSED,FSAVAIL,FSUSE%,PKNAME,PARTLABEL",
    ], timeout=5.0)
    if rc != 0 or not out.strip():
        return []
    try:
        data = json.loads(out)
        return data.get("blockdevices") or []
    except json.JSONDecodeError:
        return []


def _parsear_particion(
    node: dict,
    disco_removible: bool,
    disco_path: str,
    uso_override: dict[str, tuple[int, int, int]] | None = None,
) -> dict:
    mounts_raw = node.get("mountpoints") or ([] if not node.get("mountpoint") else [node.get("mountpoint")])
    mounts = [m for m in mounts_raw if m and m != "[SWAP]"]
    mountpoint = mounts[0] if mounts else ""
    fstype = str(node.get("fstype") or "")
    size = int(node.get("size") or 0)
    part_rm = bool(node.get("rm")) or bool(node.get("hotplug")) or disco_removible

    usado = 0
    libre = 0
    total = size
    if mountpoint:
        sv = uso_override.get(mountpoint) if uso_override and mountpoint in uso_override else _statvfs_uso(mountpoint)
        if sv:
            total, usado, libre = sv
        else:
            fsused = int(node.get("fsused") or 0)
            fsavail = int(node.get("fsavail") or 0)
            if fsused + fsavail > 0:
                usado, libre = fsused, fsavail
                total = fsused + fsavail

    pct = round((usado / total) * 100.0, 1) if mountpoint and total > 0 else 0.0
    es_critico = mountpoint in MONTAJES_CRITICOS
    es_swap = fstype == "swap" or "[SWAP]" in mounts_raw
    tiene_fs = bool(fstype) and not es_swap

    return {
        "name": str(node.get("name") or ""),
        "path": str(node.get("path") or ""),
        "disco_path": disco_path,
        "label": str(node.get("label") or node.get("partlabel") or ""),
        "uuid": str(node.get("uuid") or ""),
        "fstype": fstype,
        "size": size,
        "total": total,
        "usado": usado,
        "libre": libre,
        "porcentaje": pct,
        "alerta": _nivel_alerta(pct) if mountpoint else "normal",
        "mountpoint": mountpoint,
        "montada": bool(mountpoint),
        "removible": part_rm,
        "solo_lectura": bool(node.get("ro")),
        "es_critico": es_critico,
        "es_swap": es_swap,
        "puede_montar": tiene_fs and not mountpoint and part_rm and not es_critico,
        "puede_desmontar": bool(mountpoint) and part_rm and not es_critico,
    }


def parsear_discos(
    blockdevices: list[dict],
    sys_root: Path = Path("/sys"),
    uso_override: dict[str, tuple[int, int, int]] | None = None,
) -> dict:
    discos: list[dict] = []
    particiones_montadas_vistas: set[str] = set()
    sys_total = 0
    sys_usado = 0
    sys_libre = 0
    principal: dict | None = None

    for dev in blockdevices:
        if _es_disco_virtual(dev):
            continue
        if dev.get("type") not in ("disk", "part"):
            continue
        dev_name = str(dev.get("name") or "")
        dev_path = str(dev.get("path") or f"/dev/{dev_name}")
        tran = str(dev.get("tran") or "").lower()
        removible = bool(dev.get("rm")) or bool(dev.get("hotplug")) or tran == "usb"
        temps = leer_temperaturas_disco(dev_name, sys_root=sys_root)
        rot = _es_rotacional(dev_name, sys_root=sys_root)

        hijos_raw = dev.get("children") or []
        particiones: list[dict] = []
        if hijos_raw:
            for h in hijos_raw:
                if h.get("type") == "crypt" and h.get("children"):
                    for gh in h.get("children") or []:
                        particiones.append(_parsear_particion(gh, removible, dev_path, uso_override))
                elif h.get("type") in ("part", "lvm", "crypt"):
                    particiones.append(_parsear_particion(h, removible, dev_path, uso_override))
        elif dev.get("fstype") or dev.get("mountpoint"):
            particiones.append(_parsear_particion(dev, removible, dev_path, uso_override))

        tiene_critico = any(p["es_critico"] for p in particiones)
        alguno_montado = any(p["montada"] for p in particiones)
        modelo = str(dev.get("model") or dev.get("vendor") or dev_name).strip()

        for p in particiones:
            if p["montada"] and p["path"] not in particiones_montadas_vistas:
                particiones_montadas_vistas.add(p["path"])
                sys_total += p["total"]
                sys_usado += p["usado"]
                sys_libre += p["libre"]
            if p["mountpoint"] == "/":
                principal = {
                    **p,
                    "modelo": modelo,
                    "bus": _etiqueta_bus(dev),
                    "temperatura_c": temps["temperatura_c"],
                }

        bus = _etiqueta_bus(dev)
        tipo_medio = "NVMe" if bus == "NVMe" else ("USB" if bus == "USB" else ("HDD" if rot is True else "SSD" if rot is False else bus))

        discos.append({
            "name": dev_name,
            "path": dev_path,
            "modelo": modelo,
            "vendor": str(dev.get("vendor") or "").strip(),
            "bus": bus,
            "tipo_medio": tipo_medio,
            "size": int(dev.get("size") or 0),
            "removible": removible,
            "solo_lectura": bool(dev.get("ro")),
            "estado": str(dev.get("state") or ""),
            "temperatura_c": temps["temperatura_c"],
            "temp_max_c": temps["temp_max_c"],
            "temp_crit_c": temps["temp_crit_c"],
            "sensores": temps["sensores"],
            "puede_expulsar": removible and not tiene_critico,
            "alguno_montado": alguno_montado,
            "particiones": particiones,
        })

    if principal is None:
        sv = uso_override.get("/") if uso_override and "/" in uso_override else _statvfs_uso("/")
        if sv:
            t, u, l = sv
            pct = round((u / t) * 100.0, 1) if t > 0 else 0.0
            principal = {
                "name": "root",
                "path": "/",
                "mountpoint": "/",
                "fstype": "",
                "modelo": "Sistema",
                "bus": "Disco",
                "total": t,
                "usado": u,
                "libre": l,
                "porcentaje": pct,
                "alerta": _nivel_alerta(pct),
                "temperatura_c": None,
            }
            if sys_total == 0:
                sys_total, sys_usado, sys_libre = t, u, l

    sys_pct = round((sys_usado / sys_total) * 100.0, 1) if sys_total > 0 else 0.0
    return {
        "principal": principal,
        "sistema": {
            "total": sys_total,
            "usado": sys_usado,
            "libre": sys_libre,
            "porcentaje": sys_pct,
            "alerta": _nivel_alerta(sys_pct),
        },
        "discos": discos,
    }


def cmd_resumen() -> dict:
    entorno = detectar_entorno()
    parsed = parsear_discos(_lsblk_data())
    return {
        "ok": True,
        **parsed,
        "entorno": entorno,
        "generado": int(time.time()),
    }


def _tam_dir_seguro(
    ruta: Path,
    excluir_nombres: set[str] | None = None,
    root_dev: int | None = None,
) -> tuple[int, int]:
    """Calcula (bytes_en_disco, conteo_archivos) sin seguir symlinks ni cruzar filesystems."""
    if not os.path.lexists(ruta):
        return 0, 0
    try:
        st0 = os.lstat(ruta)
    except OSError:
        return 0, 0
    if stat.S_ISLNK(st0.st_mode):
        return 0, 0
    if not stat.S_ISDIR(st0.st_mode):
        b = st0.st_blocks * 512 if getattr(st0, "st_blocks", 0) > 0 else st0.st_size
        return b, 1

    dev = st0.st_dev if root_dev is None else root_dev
    total_b = 0
    count = 0
    vistos_inodos: set[tuple[int, int]] = set()
    pila = [str(ruta)]

    while pila:
        if _CANCEL.is_set():
            break
        actual = pila.pop()
        try:
            with os.scandir(actual) as it:
                for entry in it:
                    if _CANCEL.is_set():
                        break
                    if actual == str(ruta) and excluir_nombres and entry.name in excluir_nombres:
                        continue
                    try:
                        st = entry.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if stat.S_ISLNK(st.st_mode):
                        continue
                    if st.st_dev != dev:
                        continue
                    if stat.S_ISDIR(st.st_mode):
                        full = entry.path
                        if full in FS_EXCLUIDOS:
                            continue
                        pila.append(full)
                    elif stat.S_ISREG(st.st_mode):
                        if st.st_nlink > 1:
                            key = (st.st_dev, st.st_ino)
                            if key in vistos_inodos:
                                continue
                            vistos_inodos.add(key)
                        total_b += st.st_blocks * 512 if getattr(st, "st_blocks", 0) > 0 else st.st_size
                        count += 1
        except OSError:
            continue
    return total_b, count


def _tam_du_rapido(ruta: Path, excluir: list[str] | None = None, timeout: float = 15.0) -> int | None:
    if not ruta.exists() or not shutil.which("du"):
        return None
    cmd = ["du", "-B1", "-sx"]
    for exc in excluir or []:
        cmd.append(f"--exclude={exc}")
    cmd.append(str(ruta))
    rc, out, _ = _run(cmd, timeout=timeout)
    if _CANCEL.is_set():
        return None
    if rc == 0 and out.strip():
        try:
            return int(out.strip().splitlines()[-1].split()[0])
        except (ValueError, IndexError):
            return None
    return None


def _yay_artefactos_limpiables(yay_dir: Path) -> tuple[int, int]:
    """Calcula artefactos limpiables en ~/.cache/yay preservando completion.cache y metadatos."""
    if not yay_dir.is_dir():
        return 0, 0
    total_b = 0
    count = 0
    try:
        for pkg_dir in yay_dir.iterdir():
            if _CANCEL.is_set():
                break
            if not pkg_dir.is_dir() or pkg_dir.is_symlink():
                continue
            for entry in pkg_dir.iterdir():
                if entry.is_symlink():
                    continue
                if entry.is_dir() and entry.name in ("src", "pkg"):
                    b, c = _tam_dir_seguro(entry)
                    total_b += b
                    count += c
                elif entry.is_file() and re.search(r"\.(pkg\.tar\.\w+|tar\.\w+|zip|deb|rpm)$", entry.name):
                    try:
                        st = entry.stat(follow_symlinks=False)
                        total_b += st.st_blocks * 512 if getattr(st, "st_blocks", 0) > 0 else st.st_size
                        count += 1
                    except OSError:
                        pass
    except OSError:
        pass
    return total_b, count


def _calcular_caches_limpiables_rapido(home: Path | None = None, cache: Path | None = None, trash: Path | None = None) -> int:
    cdir = cache or XDG_CACHE
    tdir = trash or TRASH_DIR
    bdir = home or HOME
    total = 0
    total += _tam_dir_seguro(tdir / "files")[0]
    total += _tam_dir_seguro(cdir / "thumbnails")[0]
    for nombre in CACHE_APPS_SEGURA:
        total += _tam_dir_seguro(cdir / nombre)[0]
    total += _yay_artefactos_limpiables(cdir / "yay")[0]
    for rel in (cdir / "paru", cdir / "pip", cdir / "uv", cdir / "go-build", cdir / "pnpm", cdir / "yarn", bdir / ".npm/_cacache", bdir / ".cargo/registry/cache"):
        total += _tam_dir_seguro(rel)[0]
    return total


def cmd_desglose() -> dict:
    sv = _statvfs_uso("/")
    if not sv:
        return {"ok": False, "error": "No se pudo leer el espacio de /."}
    total, usado, libre = sv
    personal = _tam_du_rapido(HOME, excluir=[".cache", ".local/share/Trash"])
    if personal is None:
        personal = _tam_dir_seguro(HOME, excluir_nombres={".cache"})[0]
        personal = max(0, personal - _tam_dir_seguro(TRASH_DIR / "files")[0])
    if _CANCEL.is_set():
        return {"ok": False, "cancelado": True}
    caches_limpiables = _calcular_caches_limpiables_rapido()
    if _CANCEL.is_set():
        return {"ok": False, "cancelado": True}
    # Garantizar que los segmentos nunca excedan lo usado
    caches_limpiables = min(caches_limpiables, usado)
    personal = min(personal, max(0, usado - caches_limpiables))
    sistema_apps = max(0, usado - personal - caches_limpiables)
    return {
        "ok": True,
        "total": total,
        "usado": usado,
        "libre": libre,
        "segmentos": [
            {"id": "sistema", "nombre": "Sistema y apps", "bytes": sistema_apps},
            {"id": "personal", "nombre": "Personal", "bytes": personal},
            {"id": "caches", "nombre": "Cachés y papelera", "bytes": caches_limpiables},
            {"id": "libre", "nombre": "Disponible", "bytes": libre},
        ],
    }


def _buscar_dispositivo_lsblk(dev_path: str) -> tuple[dict | None, dict | None]:
    """Devuelve (nodo_objetivo, disco_padre) para dev_path en lsblk."""
    for disk in _lsblk_data():
        if disk.get("path") == dev_path:
            return disk, disk
        for child in disk.get("children") or []:
            if child.get("path") == dev_path:
                return child, disk
            for gc in child.get("children") or []:
                if gc.get("path") == dev_path:
                    return gc, disk
    return None, None


def _validar_unidad_removible(dev_path: str, accion: str) -> tuple[dict | None, dict | None, str]:
    if not DEV_RE.match(dev_path):
        return None, None, "Ruta de dispositivo inválida."
    nodo, padre = _buscar_dispositivo_lsblk(dev_path)
    if not nodo or not padre:
        return None, None, f"Dispositivo no encontrado: {dev_path}"
    tran = str(padre.get("tran") or "").lower()
    es_rm = bool(padre.get("rm")) or bool(padre.get("hotplug")) or tran == "usb" or bool(nodo.get("rm"))
    if not es_rm:
        return None, None, f"Operación bloqueada: {dev_path} no es una unidad removible."
    mounts_check = []
    if accion == "expulsar":
        for c in padre.get("children") or []:
            mounts_check.extend(c.get("mountpoints") or ([c.get("mountpoint")] if c.get("mountpoint") else []))
    mounts_check.extend(nodo.get("mountpoints") or ([nodo.get("mountpoint")] if nodo.get("mountpoint") else []))
    for m in mounts_check:
        if m in MONTAJES_CRITICOS:
            return None, None, f"Operación bloqueada: contiene el montaje crítico {m}."
    return nodo, padre, ""


def cmd_montar(dev_path: str) -> dict:
    nodo, _, err = _validar_unidad_removible(dev_path, "montar")
    if err:
        return {"ok": False, "error": err}
    rc, out, stderr = _run(["udisksctl", "mount", "-b", dev_path, "--no-user-interaction"], timeout=20.0)
    if rc != 0:
        return {"ok": False, "error": (stderr or out).strip() or "No se pudo montar la unidad."}
    m = re.search(r"at\s+(.+?)\.?$", out.strip())
    punto = m.group(1) if m else ""
    return {"ok": True, "mountpoint": punto, "mensaje": f"Montado en {punto}" if punto else out.strip()}


def cmd_desmontar(dev_path: str) -> dict:
    _, _, err = _validar_unidad_removible(dev_path, "desmontar")
    if err:
        return {"ok": False, "error": err}
    rc, out, stderr = _run(["udisksctl", "unmount", "-b", dev_path, "--no-user-interaction"], timeout=20.0)
    if rc != 0:
        return {"ok": False, "error": (stderr or out).strip() or "No se pudo desmontar la unidad."}
    return {"ok": True, "mensaje": f"{dev_path} desmontado con seguridad."}


def cmd_expulsar(dev_path: str) -> dict:
    _, padre, err = _validar_unidad_removible(dev_path, "expulsar")
    if err or not padre:
        return {"ok": False, "error": err}
    for c in padre.get("children") or []:
        mounts = [m for m in (c.get("mountpoints") or []) if m and m != "[SWAP]"]
        if c.get("mountpoint") and c.get("mountpoint") not in mounts:
            mounts.append(c.get("mountpoint"))
        if mounts and c.get("path"):
            rc_u, out_u, err_u = _run(["udisksctl", "unmount", "-b", c["path"], "--no-user-interaction"], timeout=20.0)
            if rc_u != 0:
                return {"ok": False, "error": (err_u or out_u).strip() or f"No se pudo desmontar {c['path']}."}
    padre_path = str(padre.get("path") or dev_path)
    rc, out, stderr = _run(["udisksctl", "power-off", "-b", padre_path, "--no-user-interaction"], timeout=20.0)
    if rc != 0:
        return {"ok": False, "error": (stderr or out).strip() or "No se pudo expulsar el dispositivo."}
    return {"ok": True, "mensaje": f"«{padre.get('model') or padre_path}» expulsado · ya puedes retirarlo."}


def _construir_breadcrumbs(ruta: Path, home: Path) -> list[dict]:
    crumbs: list[dict] = []
    if _es_dentro_de(ruta, home):
        crumbs.append({"nombre": "~", "ruta": str(home)})
        rel = ruta.relative_to(home)
        acc = home
        for part in rel.parts:
            acc = acc / part
            crumbs.append({"nombre": part, "ruta": str(acc)})
    else:
        crumbs.append({"nombre": "/", "ruta": "/"})
        acc = Path("/")
        for part in ruta.parts[1:]:
            acc = acc / part
            crumbs.append({"nombre": part, "ruta": str(acc)})
    return crumbs


def explorar_ruta(
    ruta_raw: str | Path,
    home: Path | None = None,
    top_archivos: int = 60,
    allow_roots: list[Path] | None = None,
) -> dict:
    """Escanea una carpeta sin cruzar límites de filesystem ni seguir enlaces simbólicos."""
    t0 = time.monotonic()
    base_home = (home or HOME).resolve(strict=False)
    target = Path(ruta_raw).expanduser()
    if not target.exists():
        return {"ok": False, "error": f"La ruta no existe: {target}"}
    if not target.is_dir():
        return {"ok": False, "error": f"No es una carpeta: {target}"}

    target = target.resolve(strict=False)
    try:
        root_st = os.stat(target)
    except OSError as exc:
        return {"ok": False, "error": f"Sin acceso a {target}: {exc}"}

    root_dev = root_st.st_dev
    vistos_inodos: set[tuple[int, int]] = set()
    omitidos_permiso = 0
    pesados: list[dict] = []
    hijos: list[dict] = []
    total_bytes = 0
    total_elementos = 0

    def _size_de_stat(st: os.stat_result) -> int:
        return st.st_blocks * 512 if getattr(st, "st_blocks", 0) > 0 else st.st_size

    def _walk_sub(raiz_dir: str) -> tuple[int, int, int]:
        nonlocal omitidos_permiso
        sb = 0
        sa = 0
        cnt = 0
        pila = [raiz_dir]
        while pila:
            if _CANCEL.is_set():
                break
            cur = pila.pop()
            try:
                with os.scandir(cur) as it:
                    for e in it:
                        if _CANCEL.is_set():
                            break
                        try:
                            st = e.stat(follow_symlinks=False)
                        except PermissionError:
                            omitidos_permiso += 1
                            continue
                        except OSError:
                            continue
                        if stat.S_ISLNK(st.st_mode):
                            continue
                        if st.st_dev != root_dev:
                            continue
                        if stat.S_ISDIR(st.st_mode):
                            if e.path in FS_EXCLUIDOS:
                                continue
                            pila.append(e.path)
                        elif stat.S_ISREG(st.st_mode):
                            if st.st_nlink > 1:
                                key = (st.st_dev, st.st_ino)
                                if key in vistos_inodos:
                                    continue
                                vistos_inodos.add(key)
                            b = _size_de_stat(st)
                            sb += b
                            sa += st.st_size
                            cnt += 1
                            if len(pesados) < top_archivos * 3 or b > (pesados[-1]["bytes"] if pesados else 0):
                                prot, _ = es_ruta_protegida(e.path, home=base_home, allow_roots=allow_roots)
                                pesados.append({
                                    "nombre": e.name,
                                    "ruta": e.path,
                                    "bytes": b,
                                    "apparent_bytes": st.st_size,
                                    "mtime": int(st.st_mtime),
                                    "protegida": prot,
                                })
                                if len(pesados) > top_archivos * 4:
                                    pesados.sort(key=lambda x: -x["bytes"])
                                    del pesados[top_archivos:]
            except PermissionError:
                omitidos_permiso += 1
            except OSError:
                continue
        return sb, sa, cnt

    try:
        with os.scandir(str(target)) as it:
            entries = list(it)
    except PermissionError:
        return {"ok": False, "error": f"Permiso denegado para leer {target}"}
    except OSError as exc:
        return {"ok": False, "error": str(exc)}

    for entry in entries:
        if _CANCEL.is_set():
            return {"ok": False, "cancelado": True}
        try:
            st = entry.stat(follow_symlinks=False)
        except PermissionError:
            omitidos_permiso += 1
            continue
        except OSError:
            continue
        if stat.S_ISLNK(st.st_mode):
            continue
        if st.st_dev != root_dev:
            continue
        if stat.S_ISDIR(st.st_mode):
            if entry.path in FS_EXCLUIDOS:
                continue
            b, app_b, cnt = _walk_sub(entry.path)
            prot, _ = es_ruta_protegida(entry.path, home=base_home, allow_roots=allow_roots)
            hijos.append({
                "nombre": entry.name,
                "ruta": entry.path,
                "es_dir": True,
                "bytes": b,
                "apparent_bytes": app_b,
                "elementos": cnt,
                "mtime": int(st.st_mtime),
                "protegida": prot,
            })
            total_bytes += b
            total_elementos += cnt
        elif stat.S_ISREG(st.st_mode):
            if st.st_nlink > 1:
                key = (st.st_dev, st.st_ino)
                if key in vistos_inodos:
                    continue
                vistos_inodos.add(key)
            b = _size_de_stat(st)
            prot, _ = es_ruta_protegida(entry.path, home=base_home, allow_roots=allow_roots)
            hijos.append({
                "nombre": entry.name,
                "ruta": entry.path,
                "es_dir": False,
                "bytes": b,
                "apparent_bytes": st.st_size,
                "elementos": 1,
                "mtime": int(st.st_mtime),
                "protegida": prot,
            })
            pesados.append({
                "nombre": entry.name,
                "ruta": entry.path,
                "bytes": b,
                "apparent_bytes": st.st_size,
                "mtime": int(st.st_mtime),
                "protegida": prot,
            })
            total_bytes += b
            total_elementos += 1

    if _CANCEL.is_set():
        return {"ok": False, "cancelado": True}

    hijos.sort(key=lambda x: (-x["bytes"], x["nombre"].lower()))
    for h in hijos:
        h["porcentaje"] = round((h["bytes"] / total_bytes) * 100.0, 1) if total_bytes > 0 else 0.0

    pesados.sort(key=lambda x: (-x["bytes"], x["nombre"].lower()))
    pesados = pesados[:top_archivos]
    for f in pesados:
        f["porcentaje"] = round((f["bytes"] / total_bytes) * 100.0, 1) if total_bytes > 0 else 0.0

    padre = "" if str(target) == "/" else str(target.parent)
    return {
        "ok": True,
        "ruta": str(target),
        "padre": padre,
        "breadcrumbs": _construir_breadcrumbs(target, base_home),
        "total_bytes": total_bytes,
        "total_elementos": total_elementos,
        "hijos": hijos,
        "archivos_pesados": pesados,
        "omitidos_permiso": omitidos_permiso,
        "duracion_ms": int((time.monotonic() - t0) * 1000),
    }


def _parsear_tam_humano(texto: str) -> int:
    m = re.search(r"(\d+(?:[.,]\d+)?)\s*([KMGTP]?i?B|[KMGTP])", texto, re.IGNORECASE)
    if not m:
        return 0
    val = float(m.group(1).replace(",", "."))
    unit = m.group(2).upper().rstrip("B")
    factores = {
        "": 1,
        "K": 1000, "KI": 1024,
        "M": 1000**2, "MI": 1024**2,
        "G": 1000**3, "GI": 1024**3,
        "T": 1000**4, "TI": 1024**4,
        "P": 1000**5, "PI": 1024**5,
    }
    return int(round(val * factores.get(unit, 1)))


def _escanear_paccache() -> tuple[int, int]:
    total_b = 0
    count = 0
    for args in (["paccache", "-dk2"], ["paccache", "-duk0"]):
        rc, out, _ = _run(args, timeout=8.0)
        if rc != 0 or "no candidate" in out.lower():
            continue
        m = re.search(r"(\d+)\s+candidate.*?disk space saved:\s*([^\n)]+)", out, re.IGNORECASE)
        if m:
            count += int(m.group(1))
            total_b += _parsear_tam_humano(m.group(2))
    return total_b, count


def _escanear_flatpak_unused() -> tuple[int, int]:
    rc, out, _ = _run(["flatpak", "uninstall", "--user", "--unused"], timeout=8.0, input_text="n\n")
    if not out or "nothing unused" in out.lower() or "nada sin usar" in out.lower():
        return 0, 0
    items = re.findall(r"^\s*\d+\.\s+\S+", out, re.MULTILINE)
    return 0, len(items)


def _escanear_journal() -> int:
    rc, out, _ = _run(["journalctl", "--disk-usage"], timeout=5.0)
    if rc == 0 and out.strip():
        return _parsear_tam_humano(out)
    return _tam_dir_seguro(Path("/var/log/journal"))[0]


def _escanear_container_df(cmd: str) -> tuple[int, int] | None:
    if not shutil.which(cmd):
        return None
    rc, out, _ = _run([cmd, "system", "df", "--format", "json"], timeout=6.0)
    if rc != 0 or not out.strip():
        return None
    reclaim = 0
    count = 0
    try:
        lineas = [out] if out.strip().startswith("[") else [l for l in out.splitlines() if l.strip()]
        for l in lineas:
            obj = json.loads(l)
            items = obj if isinstance(obj, list) else [obj]
            for it in items:
                rstr = str(it.get("Reclaimable") or "")
                reclaim += _parsear_tam_humano(rstr)
                try:
                    count += int(it.get("TotalCount") or 0)
                except ValueError:
                    pass
        return reclaim, count
    except (json.JSONDecodeError, ValueError):
        return None


def escanear_limpieza(
    home: Path | None = None,
    cache: Path | None = None,
    trash: Path | None = None,
    detectar_sistema: bool = True,
) -> dict:
    base_home = home or HOME
    cdir = cache or XDG_CACHE
    tdir = trash or TRASH_DIR
    items: list[dict] = []

    def _add(item_id, categoria, nombre, detalle, bytes_, elementos, nivel, requiere_pkexec=False, comando_info="", seleccionado_def=False):
        items.append({
            "id": item_id,
            "categoria": categoria,
            "nombre": nombre,
            "detalle": detalle,
            "bytes": int(bytes_),
            "elementos": int(elementos),
            "nivel": nivel,  # seguro | clave | revisar
            "requiere_pkexec": requiere_pkexec,
            "comando_info": comando_info,
            "seleccionado": bool(seleccionado_def and (bytes_ > 0 or elementos > 0)),
        })

    # 1. Papelera del usuario
    tb, tc = _tam_dir_seguro(tdir / "files")
    _add(
        "papelera", "papelera", "Papelera del usuario",
        "Archivos eliminados desde el escritorio o este estudio.",
        tb, tc, "seguro", seleccionado_def=False,
    )

    # 2. Cachés de usuario (sin tocar navegadores ni sesiones)
    mb, mc = _tam_dir_seguro(cdir / "thumbnails")
    _add(
        "cache_miniaturas", "caches", "Miniaturas regenerables",
        "Vista previa de imágenes y vídeos (~/.cache/thumbnails).",
        mb, mc, "seguro", seleccionado_def=True,
    )
    ab = 0
    ac = 0
    for nombre in CACHE_APPS_SEGURA:
        if nombre in CACHE_INTOCABLES:
            continue
        b, c = _tam_dir_seguro(cdir / nombre)
        ab += b
        ac += c
    _add(
        "cache_apps_seguro", "caches", "Cachés regenerables del sistema",
        "Shaders, fuentes y cachés seguras (sin tocar navegadores, dictado ni memoria).",
        ab, ac, "seguro", seleccionado_def=False,
    )

    # 3. Paquetes y runtimes (dinámico)
    if detectar_sistema:
        if shutil.which("paccache"):
            pb, pc = _escanear_paccache()
            _add(
                "pacman_cache", "paquetes", "Caché de paquetes (pacman)",
                "Versiones antiguas de paquetes (conserva las 2 últimas y elimina huérfanos).",
                pb, pc, "clave", requiere_pkexec=True,
                comando_info="paccache -rk2 && paccache -ruk0",
            )
        elif shutil.which("apt"):
            ab_pkg, ac_pkg = _tam_dir_seguro(Path("/var/cache/apt/archives"))
            if ab_pkg > 0:
                _add(
                    "apt_cache", "paquetes", "Caché de paquetes (apt)",
                    "Paquetes descargados por APT.",
                    ab_pkg, ac_pkg, "clave", requiere_pkexec=True,
                    comando_info="apt-get clean",
                )
        elif shutil.which("dnf"):
            dnf_dir = Path("/var/cache/libdnf5") if Path("/var/cache/libdnf5").exists() else Path("/var/cache/dnf")
            db_pkg, dc_pkg = _tam_dir_seguro(dnf_dir)
            if db_pkg > 0:
                _add(
                    "dnf_cache", "paquetes", "Caché de paquetes (dnf)",
                    "Metadatos y paquetes descargados por DNF.",
                    db_pkg, dc_pkg, "clave", requiere_pkexec=True,
                    comando_info="dnf clean packages",
                )
        if shutil.which("flatpak"):
            fb, fc = _escanear_flatpak_unused()
            if fc > 0:
                _add(
                    "flatpak_unused", "paquetes", "Runtimes Flatpak sin usar",
                    "Dependencias de Flatpak que ya no usa ninguna app.",
                    fb, fc, "seguro",
                )

    if (cdir / "yay").is_dir():
        yb, yc = _yay_artefactos_limpiables(cdir / "yay")
        _add(
            "yay_cache", "paquetes", "Artefactos de compilación (yay)",
            "Paquetes y fuentes AUR en ~/.cache/yay (preserva metadatos).",
            yb, yc, "seguro",
        )
    if (cdir / "paru").is_dir():
        pb2, pc2 = _yay_artefactos_limpiables(cdir / "paru")
        _add(
            "paru_cache", "paquetes", "Artefactos de compilación (paru)",
            "Paquetes y fuentes AUR en ~/.cache/paru.",
            pb2, pc2, "seguro",
        )

    # 4. Registros antiguos del sistema (journalctl)
    if detectar_sistema and shutil.which("journalctl"):
        jb = _escanear_journal()
        recuperable_j = max(0, jb - 50 * 1024 * 1024)
        _add(
            "journal_logs", "sistema", "Registros del sistema (journald)",
            f"Ocupa {jb / 1024**2:.0f} MB; propone conservar los últimos 50 MB.",
            recuperable_j, 1 if recuperable_j > 0 else 0, "clave",
            requiere_pkexec=True, comando_info="journalctl --vacuum-size=50M",
        )

    # 5. Cachés de desarrollo y contenedores (solo si existen)
    dev_specs = [
        ("dev_npm", "Caché de npm", base_home / ".npm/_cacache", "Paquetes cacheados por npm (~/.npm/_cacache).", "seguro"),
        ("dev_pnpm", "Caché de pnpm", cdir / "pnpm", "Caché de metadatos y paquetes de pnpm (~/.cache/pnpm).", "seguro"),
        ("dev_yarn", "Caché de yarn", cdir / "yarn", "Caché de paquetes de yarn (~/.cache/yarn).", "seguro"),
        ("dev_pip", "Caché de pip", cdir / "pip", "Wheels descargados por pip (~/.cache/pip).", "seguro"),
        ("dev_uv", "Caché de uv", cdir / "uv", "Paquetes cacheados por uv (~/.cache/uv).", "seguro"),
        ("dev_cargo", "Caché de Cargo", base_home / ".cargo/registry/cache", "Crates descargados (~/.cargo/registry/cache).", "seguro"),
        ("dev_go", "Caché de compilación Go", cdir / "go-build", "Artefactos intermedios de Go (~/.cache/go-build).", "seguro"),
    ]
    for iid, nom, ruta, det, niv in dev_specs:
        if ruta.exists():
            db, dc = _tam_dir_seguro(ruta)
            if db > 0 or dc > 0:
                _add(iid, "dev", nom, det, db, dc, niv)

    if detectar_sistema:
        for eng in ("docker", "podman"):
            df_res = _escanear_container_df(eng)
            if df_res is not None and df_res[0] > 0:
                _add(
                    f"dev_{eng}", "dev", f"Caché de compilación ({eng})",
                    f"Capas e imágenes sin usar reportadas por {eng} system df.",
                    df_res[0], df_res[1], "revisar",
                    comando_info=f"{eng} builder prune -f",
                )

    total_recuperable = sum(i["bytes"] for i in items)
    return {
        "ok": True,
        "items": items,
        "total_recuperable": total_recuperable,
        "intocables": sorted(CACHE_INTOCABLES),
        "generado": int(time.time()),
    }


def _vaciar_contenido_seguro(carpeta: Path, cache_root: Path | None = None, home_root: Path | None = None) -> tuple[int, int]:
    """Borra el contenido de una carpeta de caché ya verificada en lista blanca."""
    if not carpeta.exists() or carpeta.is_symlink():
        return 0, 0
    c_res = (cache_root or XDG_CACHE).resolve(strict=False)
    h_res = (home_root or HOME).resolve(strict=False)
    t_res = carpeta.resolve(strict=False)

    # Doble verificación: nunca borrar fuera de HOME o dentro de CACHE_INTOCABLES
    if not (_es_dentro_de(t_res, c_res) or _es_dentro_de(t_res, h_res)):
        raise ValueError(f"Bloqueado fuera de HOME/cache: {t_res}")
    if t_res == c_res or t_res == h_res:
        raise ValueError(f"Bloqueado intento de vaciar raíz: {t_res}")
    if t_res.name in CACHE_INTOCABLES:
        raise ValueError(f"Caché protegida: {t_res.name}")

    liberado = 0
    eliminados = 0
    for entry in list(carpeta.iterdir()):
        if entry.name in CACHE_INTOCABLES and _es_dentro_de(t_res, c_res):
            continue
        if entry.is_symlink() or not entry.is_dir():
            try:
                st = entry.lstat()
                b = st.st_blocks * 512 if getattr(st, "st_blocks", 0) > 0 and not entry.is_symlink() else 0
                entry.unlink(missing_ok=True)
                liberado += b
                eliminados += 1
            except OSError:
                pass
        else:
            b, c = _tam_dir_seguro(entry)
            shutil.rmtree(entry, ignore_errors=True)
            liberado += b
            eliminados += max(1, c)
    return liberado, eliminados


def _limpiar_yay_dir(yay_dir: Path, cache_root: Path, home_root: Path) -> tuple[int, int]:
    if not yay_dir.is_dir():
        return 0, 0
    liberado = 0
    eliminados = 0
    for pkg_dir in list(yay_dir.iterdir()):
        if not pkg_dir.is_dir() or pkg_dir.is_symlink():
            continue
        for entry in list(pkg_dir.iterdir()):
            if entry.is_symlink():
                continue
            if entry.is_dir() and entry.name in ("src", "pkg"):
                b, c = _vaciar_contenido_seguro(entry, cache_root=cache_root, home_root=home_root)
                shutil.rmtree(entry, ignore_errors=True)
                liberado += b
                eliminados += c
            elif entry.is_file() and re.search(r"\.(pkg\.tar\.\w+|tar\.\w+|zip|deb|rpm)$", entry.name):
                try:
                    st = entry.lstat()
                    b = st.st_blocks * 512 if getattr(st, "st_blocks", 0) > 0 else st.st_size
                    entry.unlink(missing_ok=True)
                    liberado += b
                    eliminados += 1
                except OSError:
                    pass
    return liberado, eliminados


def ejecutar_limpieza(
    ids: list[str],
    dry_run: bool = False,
    home: Path | None = None,
    cache: Path | None = None,
    trash: Path | None = None,
) -> dict:
    base_home = home or HOME
    cdir = cache or XDG_CACHE
    tdir = trash or TRASH_DIR

    unicos = [i.strip() for i in ids if i.strip()]
    if not unicos:
        return {"ok": False, "error": "No se seleccionó ningún elemento para limpiar."}

    priv_cmds: list[tuple[str, str]] = []
    resultados: list[dict] = []
    liberado_total = 0

    for iid in unicos:
        if _CANCEL.is_set():
            return {"ok": False, "cancelado": True, "error": "Limpieza cancelada."}
        if iid == "papelera":
            antes, cnt = _tam_dir_seguro(tdir / "files")
            if dry_run:
                resultados.append({"id": iid, "ok": True, "dry_run": True, "liberado": antes})
                liberado_total += antes
            elif shutil.which("gio") and trash is None:
                rc, out, err = _run(["gio", "trash", "--empty"], timeout=60.0)
                if rc == 0:
                    lib = max(0, antes - _tam_dir_seguro(tdir / "files")[0])
                    liberado_total += lib
                    resultados.append({"id": iid, "ok": True, "liberado": lib})
                else:
                    resultados.append({"id": iid, "ok": False, "error": (err or out).strip()})
            else:
                b, _ = _vaciar_contenido_seguro(tdir / "files", cache_root=tdir, home_root=base_home)
                if (tdir / "info").exists():
                    _vaciar_contenido_seguro(tdir / "info", cache_root=tdir, home_root=base_home)
                liberado_total += b
                resultados.append({"id": iid, "ok": True, "liberado": b})
        elif iid == "cache_miniaturas":
            d = cdir / "thumbnails"
            antes = _tam_dir_seguro(d)[0]
            if dry_run:
                resultados.append({"id": iid, "ok": True, "dry_run": True, "liberado": antes})
                liberado_total += antes
            else:
                b, _ = _vaciar_contenido_seguro(d, cache_root=cdir, home_root=base_home)
                liberado_total += b
                resultados.append({"id": iid, "ok": True, "liberado": b})
        elif iid == "cache_apps_seguro":
            sub_lib = 0
            for nom in CACHE_APPS_SEGURA:
                if nom in CACHE_INTOCABLES:
                    continue
                d = cdir / nom
                if dry_run:
                    sub_lib += _tam_dir_seguro(d)[0]
                elif d.exists():
                    sub_lib += _vaciar_contenido_seguro(d, cache_root=cdir, home_root=base_home)[0]
            liberado_total += sub_lib
            resultados.append({"id": iid, "ok": True, "dry_run": dry_run, "liberado": sub_lib})
        elif iid in ("yay_cache", "paru_cache"):
            d = cdir / ("yay" if iid == "yay_cache" else "paru")
            if dry_run:
                b = _yay_artefactos_limpiables(d)[0]
            else:
                b = _limpiar_yay_dir(d, cache_root=cdir, home_root=base_home)[0]
            liberado_total += b
            resultados.append({"id": iid, "ok": True, "dry_run": dry_run, "liberado": b})
        elif iid in ("dev_npm", "dev_pnpm", "dev_yarn", "dev_pip", "dev_uv", "dev_cargo", "dev_go"):
            mapa = {
                "dev_npm": base_home / ".npm/_cacache",
                "dev_pnpm": cdir / "pnpm",
                "dev_yarn": cdir / "yarn",
                "dev_pip": cdir / "pip",
                "dev_uv": cdir / "uv",
                "dev_cargo": base_home / ".cargo/registry/cache",
                "dev_go": cdir / "go-build",
            }
            d = mapa[iid]
            if dry_run:
                b = _tam_dir_seguro(d)[0]
            else:
                b = _vaciar_contenido_seguro(d, cache_root=cdir, home_root=base_home)[0] if d.exists() else 0
            liberado_total += b
            resultados.append({"id": iid, "ok": True, "dry_run": dry_run, "liberado": b})
        elif iid == "flatpak_unused":
            if dry_run:
                resultados.append({"id": iid, "ok": True, "dry_run": True, "liberado": 0})
            else:
                rc, out, err = _run(["flatpak", "uninstall", "--user", "--unused", "-y", "--noninteractive"], timeout=60.0)
                resultados.append({"id": iid, "ok": rc == 0, "error": "" if rc == 0 else (err or out).strip()})
        elif iid in ("dev_docker", "dev_podman"):
            eng = "docker" if iid == "dev_docker" else "podman"
            if dry_run:
                resultados.append({"id": iid, "ok": True, "dry_run": True, "liberado": 0})
            else:
                rc, out, err = _run([eng, "builder", "prune", "-f"], timeout=60.0)
                lib = _parsear_tam_humano(out) if rc == 0 else 0
                liberado_total += lib
                resultados.append({"id": iid, "ok": rc == 0, "liberado": lib, "error": "" if rc == 0 else (err or out).strip()})
        elif iid == "pacman_cache":
            priv_cmds.append((iid, "paccache -rk2 && paccache -ruk0"))
        elif iid == "journal_logs":
            priv_cmds.append((iid, "journalctl --vacuum-size=50M"))
        elif iid == "apt_cache":
            priv_cmds.append((iid, "apt-get clean"))
        elif iid == "dnf_cache":
            priv_cmds.append((iid, "dnf clean packages"))
        else:
            resultados.append({"id": iid, "ok": False, "error": f"Categoría desconocida: {iid}"})

    cancelado = False
    if priv_cmds:
        shell_cmd = " && ".join(cmd for _, cmd in priv_cmds)
        if dry_run:
            for iid, cmd in priv_cmds:
                resultados.append({"id": iid, "ok": True, "dry_run": True, "comando": cmd})
        elif not shutil.which("pkexec"):
            for iid, _ in priv_cmds:
                resultados.append({"id": iid, "ok": False, "error": "pkexec no está instalado."})
        else:
            rc, out, err = _run(["pkexec", "sh", "-c", shell_cmd], timeout=120.0)
            if rc in (126, 127):
                cancelado = True
                for iid, _ in priv_cmds:
                    resultados.append({"id": iid, "ok": False, "cancelado": True, "error": "Autenticación cancelada por el usuario."})
            elif rc != 0:
                msg = (err or out).strip() or "No se pudo completar la limpieza privilegiada."
                for iid, _ in priv_cmds:
                    resultados.append({"id": iid, "ok": False, "error": msg})
            else:
                for iid, _ in priv_cmds:
                    resultados.append({"id": iid, "ok": True, "privilegiado": True})

    if cancelado and not any(r.get("ok") for r in resultados):
        return {
            "ok": False,
            "cancelado": True,
            "liberado": liberado_total,
            "resultados": resultados,
            "mensaje": "Autenticación cancelada por el usuario.",
        }

    fallos = [r for r in resultados if not r.get("ok")]
    ok_all = len(fallos) == 0
    if dry_run:
        msg = f"Simulación: se liberarían ~{liberado_total / 1024**2:.0f} MB."
    elif liberado_total > 0 and not priv_cmds:
        msg = f"Liberados {liberado_total / 1024**2:.0f} MB."
    elif ok_all:
        msg = f"Limpieza completada ({liberado_total / 1024**2:.0f} MB de usuario)."
    elif cancelado:
        msg = "Limpieza de usuario completada; acciones con clave canceladas."
    else:
        msg = fallos[0].get("error") or "Limpieza finalizada con advertencias."

    return {
        "ok": ok_all,
        "cancelado": cancelado,
        "dry_run": dry_run,
        "liberado": liberado_total,
        "resultados": resultados,
        "mensaje": msg,
    }


def buscar_archivos_gigantes(
    home: Path | None = None,
    min_bytes: int = 100 * 1024 * 1024,
    limite: int = 25,
) -> list[dict]:
    """Localiza los archivos más grandes de la carpeta personal sin entrar en cachés/symlinks."""
    base = (home or HOME).resolve(strict=False)
    if not base.exists():
        return []
    try:
        root_dev = os.stat(base).st_dev
    except OSError:
        return []
    excluir_top = {".cache", ".steam", ".var", ".git"}
    res: list[dict] = []
    pila = [str(base)]
    while pila:
        if _CANCEL.is_set():
            break
        cur = pila.pop()
        try:
            with os.scandir(cur) as it:
                for entry in it:
                    if _CANCEL.is_set():
                        break
                    if cur == str(base) and entry.name in excluir_top:
                        continue
                    if entry.path == str(TRASH_DIR) or entry.name == ".git":
                        continue
                    try:
                        st = entry.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if stat.S_ISLNK(st.st_mode) or st.st_dev != root_dev:
                        continue
                    if stat.S_ISDIR(st.st_mode):
                        pila.append(entry.path)
                    elif stat.S_ISREG(st.st_mode) and st.st_size >= min_bytes:
                        b = st.st_blocks * 512 if getattr(st, "st_blocks", 0) > 0 else st.st_size
                        res.append({
                            "nombre": entry.name,
                            "ruta": entry.path,
                            "carpeta": os.path.dirname(entry.path),
                            "bytes": b,
                            "apparent_bytes": st.st_size,
                            "mtime": int(st.st_mtime),
                        })
        except OSError:
            continue
    res.sort(key=lambda x: -x["bytes"])
    return res[:limite]


def _hash_parcial(ruta: str) -> str | None:
    try:
        st = os.lstat(ruta)
        if not stat.S_ISREG(st.st_mode):
            return None
        h = hashlib.sha256()
        with open(ruta, "rb") as f:
            head = f.read(CHUNK_PARCIAL)
            h.update(head)
            if st.st_size > CHUNK_PARCIAL:
                f.seek(max(0, st.st_size - CHUNK_PARCIAL))
                h.update(f.read(CHUNK_PARCIAL))
        return h.hexdigest()
    except OSError:
        return None


def _hash_completo(ruta: str) -> str | None:
    try:
        h = hashlib.sha256()
        with open(ruta, "rb") as f:
            while True:
                if _CANCEL.is_set():
                    return None
                chunk = f.read(CHUNK_FULL)
                if not chunk:
                    break
                h.update(chunk)
        return h.hexdigest()
    except OSError:
        return None


def buscar_duplicados(
    ruta_raw: str | Path | None = None,
    min_bytes: int = 1024 * 1024,
    max_grupos: int = 50,
    home: Path | None = None,
) -> dict:
    """Detección en 3 fases bajo demanda: tamaño exacto -> hash parcial -> SHA-256 completo."""
    t0 = time.monotonic()
    base = Path(ruta_raw or (home or HOME)).expanduser().resolve(strict=False)
    if not base.is_dir():
        return {"ok": False, "error": f"No es una carpeta válida: {base}"}
    try:
        root_dev = os.stat(base).st_dev
    except OSError as exc:
        return {"ok": False, "error": str(exc)}

    excluir_dirs = {".cache", ".git", ".steam", ".var"}
    por_tam: dict[int, list[str]] = {}
    inodos_vistos: set[tuple[int, int]] = set()
    revisados = 0
    pila = [str(base)]

    # Fase 1: agrupación por tamaño exacto
    while pila:
        if _CANCEL.is_set():
            return {"ok": False, "cancelado": True}
        cur = pila.pop()
        try:
            with os.scandir(cur) as it:
                for entry in it:
                    if _CANCEL.is_set():
                        return {"ok": False, "cancelado": True}
                    if entry.name in excluir_dirs or entry.path in FS_EXCLUIDOS:
                        continue
                    try:
                        st = entry.stat(follow_symlinks=False)
                    except OSError:
                        continue
                    if stat.S_ISLNK(st.st_mode) or st.st_dev != root_dev:
                        continue
                    if stat.S_ISDIR(st.st_mode):
                        pila.append(entry.path)
                    elif stat.S_ISREG(st.st_mode) and st.st_size >= min_bytes:
                        key = (st.st_dev, st.st_ino)
                        if key in inodos_vistos:
                            continue
                        inodos_vistos.add(key)
                        revisados += 1
                        por_tam.setdefault(st.st_size, []).append(entry.path)
        except OSError:
            continue

    # Fase 2: hash parcial (inicio + final)
    por_parcial: dict[tuple[int, str], list[str]] = {}
    for tam_b, rutas in por_tam.items():
        if len(rutas) < 2:
            continue
        for r in rutas:
            if _CANCEL.is_set():
                return {"ok": False, "cancelado": True}
            hp = _hash_parcial(r)
            if hp:
                por_parcial.setdefault((tam_b, hp), []).append(r)

    # Fase 3: SHA-256 completo en streaming
    por_sha: dict[tuple[int, str], list[str]] = {}
    for (tam_b, _), rutas in por_parcial.items():
        if len(rutas) < 2:
            continue
        for r in rutas:
            if _CANCEL.is_set():
                return {"ok": False, "cancelado": True}
            hf = _hash_completo(r)
            if hf:
                por_sha.setdefault((tam_b, hf), []).append(r)

    grupos: list[dict] = []
    ahorro_total = 0
    for (tam_b, sha), rutas in por_sha.items():
        if len(rutas) < 2:
            continue
        rutas_ord = sorted(rutas)
        ahorro = tam_b * (len(rutas_ord) - 1)
        ahorro_total += ahorro
        grupos.append({
            "sha256": sha[:16],
            "bytes": tam_b,
            "copias": len(rutas_ord),
            "ahorro": ahorro,
            "archivos": [{"nombre": os.path.basename(p), "ruta": p, "carpeta": os.path.dirname(p)} for p in rutas_ord],
        })

    grupos.sort(key=lambda g: -g["ahorro"])
    return {
        "ok": True,
        "ruta": str(base),
        "revisados": revisados,
        "grupos": grupos[:max_grupos],
        "total_grupos": len(grupos),
        "ahorro_potencial": ahorro_total,
        "duracion_ms": int((time.monotonic() - t0) * 1000),
    }


def detectar_snapshots() -> dict:
    """Detecta snapshots Btrfs / Snapper / Timeshift si existen; degradación limpia si no."""
    lista: list[dict] = []
    sistema = ""

    if shutil.which("snapper"):
        rc, out, _ = _run(["snapper", "--csvout", "list-configs"], timeout=4.0)
        if rc == 0 and out.strip():
            for line in out.splitlines()[1:]:
                cfg = line.split(",")[0].strip()
                if not cfg:
                    continue
                rc_l, out_l, _ = _run(["snapper", "-c", cfg, "--jsonout", "list"], timeout=6.0)
                if rc_l == 0 and out_l.strip():
                    try:
                        snaps = json.loads(out_l).get(cfg, [])
                        sistema = "Snapper (Btrfs)"
                        for s in snaps:
                            if str(s.get("number")) == "0":
                                continue
                            lista.append({
                                "id": f"{cfg}#{s.get('number')}",
                                "nombre": f"{cfg} · {s.get('description') or 'Snapshot'}",
                                "fecha": str(s.get("date") or ""),
                                "bytes": 0,
                            })
                    except json.JSONDecodeError:
                        pass

    if not lista and Path("/timeshift/snapshots").is_dir():
        sistema = "Timeshift"
        try:
            for d in sorted(Path("/timeshift/snapshots").iterdir()):
                if d.is_dir():
                    b, _ = _tam_dir_seguro(d)
                    lista.append({"id": d.name, "nombre": d.name, "fecha": d.name.replace("_", " "), "bytes": b})
        except OSError:
            pass

    if not lista:
        ts_cfg = Path("/etc/timeshift/timeshift.json")
        detalle = "No hay instantáneas activas (el sistema raíz usa ext4 sin snapshots configurados)."
        if ts_cfg.exists():
            try:
                cfg = json.loads(ts_cfg.read_text(encoding="utf-8", errors="ignore"))
                if str(cfg.get("btrfs_mode")).lower() == "false" and not Path("/timeshift").exists():
                    detalle = "Timeshift está instalado, pero aún no tiene instantáneas creadas en /timeshift."
            except (OSError, json.JSONDecodeError):
                pass
        return {"aplica": False, "sistema": "", "snapshots": [], "detalle": detalle}

    return {
        "aplica": True,
        "sistema": sistema,
        "snapshots": lista,
        "detalle": f"{len(lista)} instantánea(s) detectada(s) en {sistema}.",
    }


def _consultar_smart_discos(discos: list[dict], elevado: bool = False) -> tuple[list[dict], bool, bool]:
    """Lee métricas básicas de salud desde sysfs y smartctl/nvme (elevado bajo demanda vía pkexec)."""
    salud_discos: list[dict] = []
    requiere_priv = False
    cancelado = False

    for d in discos:
        if d.get("removible") and d.get("bus") == "USB":
            continue
        dev_path = d["path"]
        item = {
            "name": d["name"],
            "path": dev_path,
            "modelo": d["modelo"],
            "bus": d["bus"],
            "tipo_medio": d["tipo_medio"],
            "temperatura_c": d.get("temperatura_c"),
            "temp_crit_c": d.get("temp_crit_c"),
            "estado_smart": "Desconocido",
            "desgaste_pct": None,
            "horas_uso": None,
            "ciclos_encendido": None,
            "requiere_privilegios": False,
        }
        if shutil.which("smartctl"):
            cmd = ["smartctl", "-HjA", dev_path]
            if elevado and shutil.which("pkexec"):
                cmd = ["pkexec", *cmd]
            rc, out, err = _run(cmd, timeout=25.0 if elevado else 5.0)
            if elevado and rc in (126, 127):
                cancelado = True
                requiere_priv = True
                item["requiere_privilegios"] = True
            elif out.strip().startswith("{"):
                try:
                    data = json.loads(out)
                    passed = (data.get("smart_status") or {}).get("passed")
                    msgs = " ".join(str(m.get("string", "")) for m in ((data.get("smartctl") or {}).get("messages") or []))
                    if "permission denied" in msgs.lower() or (rc != 0 and passed is None):
                        requiere_priv = True
                        item["requiere_privilegios"] = True
                    elif passed is True:
                        item["estado_smart"] = "Saludable"
                    elif passed is False:
                        item["estado_smart"] = "Alerta SMART"
                    nvme_log = data.get("nvme_smart_health_information_log") or {}
                    if "percentage_used" in nvme_log:
                        item["desgaste_pct"] = int(nvme_log["percentage_used"])
                    if "power_on_hours" in nvme_log:
                        item["horas_uso"] = int(nvme_log["power_on_hours"])
                    elif "power_on_time" in data and isinstance(data["power_on_time"], dict):
                        item["horas_uso"] = data["power_on_time"].get("hours")
                    if "power_cycles" in nvme_log:
                        item["ciclos_encendido"] = int(nvme_log["power_cycles"])
                    elif "power_cycle_count" in data:
                        item["ciclos_encendido"] = data.get("power_cycle_count")
                    if item["temperatura_c"] is None and isinstance(data.get("temperature"), dict):
                        item["temperatura_c"] = data["temperature"].get("current")
                except json.JSONDecodeError:
                    if rc != 0:
                        requiere_priv = True
                        item["requiere_privilegios"] = True
            elif "permission denied" in (out + err).lower() or rc != 0:
                requiere_priv = True
                item["requiere_privilegios"] = True
        else:
            item["estado_smart"] = "smartctl no instalado"

        salud_discos.append(item)
    return salud_discos, requiere_priv, cancelado


def cmd_salud(smart_elevado: bool = False, min_mb: int = 100) -> dict:
    discos_info = parsear_discos(_lsblk_data())["discos"]
    smart_discos, req_priv, cancelado = _consultar_smart_discos(discos_info, elevado=smart_elevado)
    snaps = detectar_snapshots()
    gigantes = buscar_archivos_gigantes(min_bytes=max(1, min_mb) * 1024 * 1024, limite=25)
    return {
        "ok": not cancelado,
        "cancelado": cancelado,
        "mensaje": "Autenticación SMART cancelada." if cancelado else "",
        "smart": {
            "discos": smart_discos,
            "requiere_privilegios": req_priv,
            "tiene_pkexec": bool(shutil.which("pkexec")),
        },
        "snapshots": snaps,
        "gigantes": gigantes,
        "min_mb": min_mb,
        "generado": int(time.time()),
    }


def _parse_flag_int(args: list[str], flag: str, default: int) -> int:
    for i, a in enumerate(args):
        if a == flag and i + 1 < len(args):
            try:
                return int(args[i + 1])
            except ValueError:
                return default
        if a.startswith(flag + "="):
            try:
                return int(a.split("=", 1)[1])
            except ValueError:
                return default
    return default


def main(argv: list[str]) -> int:
    _set_pdeathsig()
    _install_signal_handlers()
    if not argv:
        return _emit(cmd_resumen(), 0)

    orden = argv[0]
    resto = argv[1:]
    dry_run = "--dry-run" in resto

    if orden == "resumen":
        r = cmd_resumen()
    elif orden == "desglose":
        r = cmd_desglose()
    elif orden == "montar" and resto:
        r = cmd_montar(resto[0])
    elif orden == "desmontar" and resto:
        r = cmd_desmontar(resto[0])
    elif orden == "expulsar" and resto:
        r = cmd_expulsar(resto[0])
    elif orden == "explorar" and resto:
        r = explorar_ruta(resto[0])
    elif orden == "escanear-limpieza":
        r = escanear_limpieza()
    elif orden == "limpiar" and resto:
        ids = [x for x in resto[0].split(",") if x.strip()]
        r = ejecutar_limpieza(ids, dry_run=dry_run)
    elif orden == "salud":
        min_mb = _parse_flag_int(resto, "--min-mb", 100)
        r = cmd_salud(smart_elevado="--smart-elevado" in resto, min_mb=min_mb)
    elif orden == "duplicados":
        pos = [a for a in resto if not a.startswith("--") and not a.isdigit()]
        ruta = pos[0] if pos else str(HOME)
        min_kb = _parse_flag_int(resto, "--min-kb", 1024)
        r = buscar_duplicados(ruta, min_bytes=max(1, min_kb) * 1024)
    elif orden == "papelera" and resto:
        r = mover_a_papelera(resto[0], dry_run=dry_run)
    else:
        print(__doc__, file=sys.stderr)
        return 2

    return _emit(r, 0 if r.get("ok", False) or r.get("cancelado") else 1)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
