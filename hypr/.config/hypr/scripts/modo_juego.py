#!/usr/bin/env python3
"""Backend del panel Modo Juego de ORION.

Provee telemetría en vivo, diagnóstico de la pila de juegos, biblioteca Steam/Sober
con perfiles por juego, gestor de procesos agrupados (RAM/VRAM reales) y acciones
seguras para optimizar el PC antes y durante las partidas.
"""
from __future__ import annotations

import argparse
from collections import defaultdict
import glob
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

# ── Rutas ──────────────────────────────────────────────────────────────────
def _conf_dir() -> Path:
    return Path(os.environ.get("XDG_CONFIG_HOME") or (Path.home() / ".config")) / "orion"


def _run_dir() -> Path:
    return Path(os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}")


def _prefs_json() -> Path:
    return _conf_dir() / "modo-juego.json"


def _env_global() -> Path:
    return _conf_dir() / "modo-juego.env"


def _juegos_env_dir() -> Path:
    return _conf_dir() / "juegos"


def _pids_pausados_file() -> Path:
    return _run_dir() / "juego-pids-pausados"


def _congeladas_file() -> Path:
    return _run_dir() / "juego-congeladas"


def _cpu_prev_file() -> Path:
    return _run_dir() / "modo-juego-cpu.prev"


DEFAULT_PREFS = {
    "AUTO_AVISO_JUEGO": "1",
    "AUTO_CONGELAR_NAVEGADORES": "0",
    "AUTO_CONGELAR_SPOTIFY": "1",
    "AUTO_CONGELAR_SYNCTHING": "1",
    "AUTO_EASYEFFECTS_BYPASS": "1",
    "FSR_RES": "1280x720",
    "FSR_FPS": "0",
    "FSR_OVERLAY": "1",
    "FSR_HUD": "0",
    "FSR_VRR": "auto",
    "FSR_SHARPNESS": "",
}

CLAVES_PREFS = set(DEFAULT_PREFS.keys())
CLAVES_JUEGO = {"FSR_RES", "FSR_FPS", "FSR_OVERLAY", "FSR_HUD", "FSR_VRR", "FSR_SHARPNESS"}

PRESETS = {
    "max_fps": {"FSR_RES": "960x540", "FSR_FPS": "0", "FSR_OVERLAY": "0", "FSR_VRR": "auto"},
    "equilibrado": {"FSR_RES": "1280x720", "FSR_FPS": "0", "FSR_OVERLAY": "1", "FSR_VRR": "auto"},
    "nativo": {"FSR_RES": "native", "FSR_FPS": "0", "FSR_OVERLAY": "1", "FSR_VRR": "auto"},
    "fresco": {"FSR_RES": "1280x720", "FSR_FPS": "40", "FSR_OVERLAY": "1", "FSR_VRR": "auto"},
}

HERRAMIENTAS_STEAM = re.compile(
    r"^(?:Proton(?:\b|_)|Steam Linux Runtime\b|Steamworks Common Redistributables\b|SteamVR\b)",
    re.I,
)
VDF_PATRON = re.compile(r'\s+|//[^\n]*|"(?:\\.|[^"\\])*"|[{}]|.', re.DOTALL)

PROTEGIDOS = {
    "hyprland",
    "qs",
    "quickshell",
    "xwayland",
    "pipewire",
    "pipewire-pulse",
    "wireplumber",
    "dbus-broker",
    "dbus-daemon",
    "systemd",
    "sddm",
    "gamemoded",
    "hypridle",
    "hyprpolkitagent",
    "xdg-desktop-portal",
    "xdg-desktop-portal-hyprland",
    "xdg-desktop-portal-gtk",
    "xdg-desktop-por",
    "xdg-document-po",
    "xdg-permission-",
    "gnome-keyring-d",
    "gcr-ssh-agent",
    "dconf-service",
    "keyd",
    "easyeffects",
    "steam",
    "steamwebhelper",
    "gameoverlayui",
    "gamescope",
    "gamescope-wl",
    "wineserver",
    "wine64-preloader",
    "wine-preloader",
    "reaper",
    "proton",
    "sober",
    "gamemoderun",
    "umu-run",
    "steam-runtime-l",
    "pressure-vessel",
    "pv-bwrap",
    "srt-bwrap",
    "bash",
    "zsh",
    "python",
    "python3",
    "bwrap",
    "flatpak",
    "xdg-dbus-proxy",
}

SOLO_MANUAL = {
    "kitty",
    "kitten",
    "agy",
    "kdeconnectd",
    "udiskie",
    "syncthing",
    "hyprsunset",
    "hyprpaper",
    "swww-daemon",
    "wl-paste",
    "cliphist",
    "buds-tray",
    "buds-manager-da",
}

_WRAPPERS_CONTENEDOR = {
    "bwrap",
    "flatpak",
    "xdg-dbus-proxy",
    "python",
    "python3",
    "sh",
    "bash",
}

GRUPOS_AMIGABLES = {
    "zapzap": "ZapZap (WhatsApp)",
    "opera": "Opera GX",
    "firefox": "Firefox",
    "spotify": "Spotify",
    "steamwebhelper": "Steam WebHelper",
    "vesktop": "Discord / Vesktop",
    "syncthing": "Syncthing",
    "code": "VS Code",
    "electron": "Electron",
    "easyeffects": "EasyEffects",
    "chromium": "Chromium",
    "chrome": "Google Chrome",
    "brave": "Brave",
    "zen": "Zen Browser",
    "telegram": "Telegram",
    "obs": "OBS Studio",
    "vlc": "VLC",
    "mpv": "mpv",
    "gimp": "GIMP",
    "blender": "Blender",
    "libreoffice": "LibreOffice",
    "obsidian": "Obsidian",
    "qbittorrent": "qBittorrent",
    "kdeconnectd": "KDE Connect",
    "udiskie": "Udiskie",
    "kitty": "Kitty",
    "agy": "Antigravity",
    "buds-tray": "Buds Tray",
    "buds-manager-da": "Buds Manager",
}


# ── Utilidades básicas ─────────────────────────────────────────────────────
def _leer_texto(ruta: Path) -> str:
    try:
        return ruta.read_text(encoding="utf-8", errors="ignore").strip()
    except OSError:
        return ""


def _leer_kv(ruta: Path) -> dict[str, str]:
    datos: dict[str, str] = {}
    if not ruta.is_file():
        return datos
    for linea in _leer_texto(ruta).splitlines():
        linea = linea.strip()
        if not linea or linea.startswith("#") or "=" not in linea:
            continue
        k, v = linea.split("=", 1)
        datos[k.strip()] = v.strip()
    return datos


def _escribir_atomico(ruta: Path, contenido: str, modo: int = 0o600) -> None:
    ruta.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp = tempfile.mkstemp(prefix=f".{ruta.name}-", dir=ruta.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as salida:
            salida.write(contenido)
        os.chmod(tmp, modo)
        os.replace(tmp, ruta)
    finally:
        Path(tmp).unlink(missing_ok=True)


def _run_cmd(cmd: list[str], timeout: float = 3.0) -> tuple[int, str]:
    try:
        r = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        return r.returncode, (r.stdout or "").strip()
    except (OSError, subprocess.TimeoutExpired):
        return 1, ""


def _validar_valor(clave: str, valor: str) -> str:
    v = valor.strip()
    if clave.startswith("AUTO_"):
        if v not in ("0", "1"):
            raise ValueError(f"{clave} debe ser 0 o 1")
        return v
    if clave == "FSR_RES":
        if v != "native" and not re.fullmatch(r"[1-9][0-9]{1,4}x[1-9][0-9]{1,4}", v):
            raise ValueError("FSR_RES debe ser native o una resolución como 1280x720")
        return v
    if clave == "FSR_FPS":
        if not re.fullmatch(r"[0-9]{1,4}", v):
            raise ValueError("FSR_FPS debe ser un entero entre 0 y 9999")
        return str(int(v))
    if clave in ("FSR_OVERLAY", "FSR_HUD"):
        if v not in ("0", "1"):
            raise ValueError(f"{clave} debe ser 0 o 1")
        return v
    if clave == "FSR_VRR":
        if v not in ("auto", "0", "1"):
            raise ValueError("FSR_VRR debe ser auto, 0 o 1")
        return v
    if clave == "FSR_SHARPNESS":
        if v != "" and (not re.fullmatch(r"[0-9]{1,2}", v) or int(v) > 20):
            raise ValueError("FSR_SHARPNESS debe estar vacío o ser un entero entre 0 y 20")
        return v if v == "" else str(int(v))
    raise ValueError(f"Clave no permitida: {clave}")


def _escribir_env(ruta: Path, datos: dict[str, str], claves: set[str]) -> None:
    lineas = ["# Gestionado por Modo Juego (ORION)"]
    for k in sorted(claves):
        if k in datos and datos[k] != "":
            lineas.append(f"{k}={datos[k]}")
    _escribir_atomico(ruta, "\n".join(lineas) + "\n", 0o644)


def cargar_prefs() -> dict[str, str]:
    prefs = dict(DEFAULT_PREFS)
    ruta_json = _prefs_json()
    if ruta_json.is_file():
        try:
            raw = json.loads(ruta_json.read_text(encoding="utf-8"))
            if isinstance(raw, dict):
                for k, v in raw.items():
                    if k in CLAVES_PREFS:
                        try:
                            prefs[k] = _validar_valor(k, str(v))
                        except ValueError:
                            pass
        except (OSError, json.JSONDecodeError):
            pass
    else:
        for k, v in _leer_kv(_env_global()).items():
            if k in CLAVES_PREFS:
                try:
                    prefs[k] = _validar_valor(k, v)
                except ValueError:
                    pass
    return prefs


def guardar_prefs(cambios: dict[str, str]) -> dict[str, str]:
    prefs = cargar_prefs()
    for k, v in cambios.items():
        if k not in CLAVES_PREFS:
            raise ValueError(f"Preferencia desconocida: {k}")
        prefs[k] = _validar_valor(k, v)
    _escribir_atomico(_prefs_json(), json.dumps(prefs, indent=2, sort_keys=True) + "\n", 0o644)
    _escribir_env(_env_global(), prefs, CLAVES_PREFS)
    return prefs


def _preset_actual(prefs: dict[str, str]) -> str:
    for nombre, valores in PRESETS.items():
        if all(prefs.get(k) == v for k, v in valores.items()):
            return nombre
    return "personalizado"


# ── Parser VDF (Steam) ─────────────────────────────────────────────────────
def _analizar_vdf(texto: str) -> dict:
    tokens = [t for t in VDF_PATRON.finditer(texto) if not t.group().isspace() and not t.group().startswith("//")]
    indice = 0

    def objeto(anidado: bool = False) -> dict:
        nonlocal indice
        entradas: dict = {}
        while indice < len(tokens):
            clave = tokens[indice]
            if clave.group() == "}" and anidado:
                indice += 1
                return entradas
            if not clave.group().startswith('"'):
                raise ValueError("Formato VDF no reconocido")
            nombre = json.loads(clave.group())
            indice += 1
            if indice >= len(tokens):
                raise ValueError("VDF incompleto")
            valor = tokens[indice]
            indice += 1
            if valor.group() == "{":
                entradas[nombre] = objeto(True)
            elif valor.group().startswith('"'):
                entradas[nombre] = json.loads(valor.group())
            else:
                raise ValueError("Valor VDF no reconocido")
        if anidado:
            raise ValueError("Objeto VDF sin cierre")
        return entradas

    return objeto()


# ── Telemetría y salud ─────────────────────────────────────────────────────
def _frec_activa(ruta: Path) -> str:
    for linea in _leer_texto(ruta).splitlines():
        if "*" in linea:
            partes = linea.split()
            for p in partes:
                if "Mhz" in p or "MHz" in p:
                    return p
    return "n/d"


def _hwmon_por_nombre(nombre: str) -> Path | None:
    for hw in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        if _leer_texto(hw / "name") == nombre:
            return hw
    return None


def _leer_cpu_stat() -> tuple[int, int]:
    linea = ""
    try:
        with open("/proc/stat", "r", encoding="utf-8") as f:
            linea = f.readline()
    except OSError:
        return 0, 0
    partes = linea.split()
    if len(partes) < 5 or partes[0] != "cpu":
        return 0, 0
    vals = [int(x) for x in partes[1:9]]
    total = sum(vals)
    idle = vals[3] + (vals[4] if len(vals) > 4 else 0)
    return total, idle


def _cpu_uso_pct() -> int:
    prev_path = _cpu_prev_file()
    t2, i2 = _leer_cpu_stat()
    t1 = i1 = 0
    if prev_path.is_file():
        partes = _leer_texto(prev_path).split()
        if len(partes) == 2 and all(p.isdigit() for p in partes):
            t1, i1 = int(partes[0]), int(partes[1])
    if t1 == 0 or t2 <= t1:
        t1, i1 = t2, i2
        time.sleep(0.08)
        t2, i2 = _leer_cpu_stat()
    try:
        _escribir_atomico(prev_path, f"{t2} {i2}\n", 0o600)
    except OSError:
        pass
    dt = t2 - t1
    if dt <= 0:
        return 0
    return max(0, min(100, round((1.0 - (i2 - i1) / dt) * 100)))


def _estado_escritorio() -> dict[str, str]:
    run = _run_dir()
    sig = os.environ.get("HYPRLAND_INSTANCE_SIGNATURE", "")
    candidatos = []
    if sig:
        sig_limpia = re.sub(r"[^A-Za-z0-9_-]", "", sig)
        p = run / f"hypr-escritorio-{sig_limpia}.state"
        if p.is_file():
            candidatos.append(p)
    if not candidatos:
        candidatos = sorted(run.glob("hypr-escritorio-*.state"), key=lambda x: x.stat().st_mtime, reverse=True)
    return _leer_kv(candidatos[0]) if candidatos else {}


def _bateria_info() -> tuple[bool, int]:
    cargador = False
    nivel = -1
    for d in Path("/sys/class/power_supply").glob("*"):
        tipo = _leer_texto(d / "type")
        if tipo == "Mains" and _leer_texto(d / "online") == "1":
            cargador = True
        elif tipo == "Battery":
            cap = _leer_texto(d / "capacity")
            if cap.isdigit():
                nivel = int(cap)
    return cargador, nivel


def _gpu_card() -> Path | None:
    for d in sorted(Path("/sys/class/drm").glob("card[0-9]*")):
        dev = d / "device"
        if (dev / "power_dpm_force_performance_level").exists():
            return dev
    return None


def telemetria() -> dict:
    # CPU
    cpu_pct = _cpu_uso_pct()
    freqs = []
    for f in Path("/sys/devices/system/cpu").glob("cpu[0-9]*/cpufreq/scaling_cur_freq"):
        txt = _leer_texto(f)
        if txt.isdigit():
            freqs.append(int(txt) // 1000)
    cpu_mhz = max(freqs) if freqs else 0
    k10 = _hwmon_por_nombre("k10temp")
    cpu_temp = 0
    if k10:
        t = _leer_texto(k10 / "temp1_input")
        if t.isdigit():
            cpu_temp = int(t) // 1000
    cpu_gov = _leer_texto(Path("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor")) or "n/d"
    cpu_epp = _leer_texto(Path("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference")) or "n/d"

    # GPU
    gpu_dev = _gpu_card()
    gpu_pct = 0
    vram_used_mb = vram_total_mb = gtt_used_mb = gtt_total_mb = 0
    gpu_sclk = gpu_mclk = gpu_fclk = gpu_nivel = ppfeature = "n/d"
    gpu_temp = 0
    gpu_ppt_w = 0.0
    if gpu_dev:
        busy = _leer_texto(gpu_dev / "gpu_busy_percent")
        if busy.isdigit():
            gpu_pct = int(busy)
        vu = _leer_texto(gpu_dev / "mem_info_vram_used")
        vt = _leer_texto(gpu_dev / "mem_info_vram_total")
        gu = _leer_texto(gpu_dev / "mem_info_gtt_used")
        gt = _leer_texto(gpu_dev / "mem_info_gtt_total")
        vram_used_mb = int(vu) // (1024 * 1024) if vu.isdigit() else 0
        vram_total_mb = int(vt) // (1024 * 1024) if vt.isdigit() else 0
        gtt_used_mb = int(gu) // (1024 * 1024) if gu.isdigit() else 0
        gtt_total_mb = int(gt) // (1024 * 1024) if gt.isdigit() else 0
        gpu_sclk = _frec_activa(gpu_dev / "pp_dpm_sclk")
        gpu_mclk = _frec_activa(gpu_dev / "pp_dpm_mclk")
        gpu_fclk = _frec_activa(gpu_dev / "pp_dpm_fclk")
        gpu_nivel = _leer_texto(gpu_dev / "power_dpm_force_performance_level") or "n/d"
        ppfeature = _leer_texto(Path("/sys/module/amdgpu/parameters/ppfeaturemask")) or "n/d"
        amd_hw = _hwmon_por_nombre("amdgpu")
        if amd_hw:
            gt_txt = _leer_texto(amd_hw / "temp1_input")
            if gt_txt.isdigit():
                gpu_temp = int(gt_txt) // 1000
            pw_txt = _leer_texto(amd_hw / "power1_input")
            if pw_txt.isdigit():
                gpu_ppt_w = round(int(pw_txt) / 1_000_000.0, 1)

    # RAM / Swap / zram
    mem: dict[str, int] = {}
    for linea in _leer_texto(Path("/proc/meminfo")).splitlines():
        if ":" not in linea:
            continue
        k, v = linea.split(":", 1)
        num = v.strip().split()[0]
        if num.isdigit():
            mem[k] = int(num)
    ram_total_mb = mem.get("MemTotal", 0) // 1024
    ram_disp_mb = mem.get("MemAvailable", 0) // 1024
    ram_usada_mb = max(0, ram_total_mb - ram_disp_mb)
    swap_total_mb = mem.get("SwapTotal", 0) // 1024
    swap_usada_mb = max(0, swap_total_mb - (mem.get("SwapFree", 0) // 1024))
    zram_orig_mb = 0
    zram_stat = _leer_texto(Path("/sys/block/zram0/mm_stat")).split()
    if zram_stat and zram_stat[0].isdigit():
        zram_orig_mb = int(zram_stat[0]) // (1024 * 1024)

    # Energía, estado y servicios
    rc_pp, perfil_pp = _run_cmd(["powerprofilesctl", "get"], 1.5)
    perfil_pp = perfil_pp if rc_pp == 0 and perfil_pp else "n/d"
    plataforma = _leer_texto(Path("/sys/firmware/acpi/platform_profile")) or "n/d"
    cargador, bateria_pct = _bateria_info()
    potencia = _leer_kv(Path("/run/juego-potencia.estado"))
    esc = _estado_escritorio()
    juego_activo = esc.get("juego_activo") == "true" or (_run_dir() / "juego-activo").exists()
    no_molestar = esc.get("no_molestar") == "true"

    rc_scx, scx_out = _run_cmd(["scxctl", "get"], 1.5)
    scx_modo = "inactivo"
    scx_sched = "n/d"
    if rc_scx == 0 and scx_out:
        m = re.search(r"running\s+(\S+)\s+in\s+(\S+)\s+mode", scx_out)
        if m:
            scx_sched, scx_modo = m.group(1), m.group(2)
        else:
            scx_modo = scx_out
    elif Path("/sys/kernel/sched_ext/root/ops").is_file():
        scx_sched = _leer_texto(Path("/sys/kernel/sched_ext/root/ops")) or "activo"
        scx_modo = "activo"

    _, gm_svc = _run_cmd(["systemctl", "--user", "is-active", "gamemoded.service"], 1.5)
    _, ananicy_svc = _run_cmd(["systemctl", "is-active", "ananicy-cpp.service"], 1.5)
    gs_bin = shutil.which("gamescope") or ""
    gs_cap = False
    if gs_bin and shutil.which("getcap"):
        _, cap_out = _run_cmd(["getcap", gs_bin], 1.5)
        gs_cap = "cap_sys_nice" in cap_out
    ntsync_ok = Path("/dev/ntsync").exists()
    mangohud_ok = bool(shutil.which("mangohud"))
    split_lock = _leer_texto(Path("/proc/sys/kernel/split_lock_mitigate"))
    vrr_ok = False
    if shutil.which("hyprctl"):
        rc_m, mon_txt = _run_cmd(["hyprctl", "monitors", "-j"], 1.5)
        if rc_m == 0 and mon_txt:
            try:
                mons = json.loads(mon_txt)
                if mons:
                    foc = next((x for x in mons if x.get("focused")), mons[0])
                    vrr_ok = bool(foc.get("vrr") or foc.get("hardwareDetails", {}).get("vrrCapable"))
            except json.JSONDecodeError:
                pass

    salud = [
        {"id": "ntsync", "nombre": "NTSYNC", "ok": ntsync_ok, "detalle": "/dev/ntsync" if ntsync_ok else "no cargado"},
        {"id": "scx", "nombre": "scx_lavd", "ok": scx_modo not in ("inactivo", "n/d"), "detalle": f"{scx_sched} ({scx_modo})"},
        {"id": "gpu_dpm", "nombre": "GPU DPM", "ok": potencia.get("gpu_gestionada") == "1", "detalle": gpu_nivel},
        {"id": "ppfeature", "nombre": "ppfeaturemask", "ok": ppfeature == "0xffffffff", "detalle": ppfeature},
        {"id": "gamemode", "nombre": "GameMode", "ok": gm_svc == "active", "detalle": gm_svc or "inactivo"},
        {"id": "gamescope", "nombre": "Gamescope RT", "ok": bool(gs_bin) and gs_cap, "detalle": "cap_sys_nice" if gs_cap else "sin RT"},
        {"id": "mangohud", "nombre": "MangoHud", "ok": mangohud_ok, "detalle": "instalado" if mangohud_ok else "no instalado"},
        {"id": "ananicy", "nombre": "ananicy-cpp", "ok": ananicy_svc == "active", "detalle": ananicy_svc or "inactivo"},
        {"id": "split_lock", "nombre": "Split Lock", "ok": split_lock == "0", "detalle": f"valor={split_lock or 'n/d'}"},
        {"id": "vrr", "nombre": "VRR", "ok": vrr_ok, "detalle": "compatible" if vrr_ok else "no detectado"},
    ]

    vram_pct = round(vram_used_mb * 100 / vram_total_mb) if vram_total_mb > 0 else 0
    ram_pct = round(ram_usada_mb * 100 / ram_total_mb) if ram_total_mb > 0 else 0

    return {
        "modo_juego": {
            "activo": juego_activo,
            "manual": esc.get("juego", "automatico"),
            "no_molestar": no_molestar,
        },
        "energia": {
            "perfil": perfil_pp,
            "plataforma": plataforma,
            "cargador": cargador,
            "bateria_pct": bateria_pct,
        },
        "potencia": potencia,
        "scx": {"scheduler": scx_sched, "modo": scx_modo},
        "hardware": {
            "cpu": {"uso_pct": cpu_pct, "mhz": cpu_mhz, "temp": cpu_temp, "governor": cpu_gov, "epp": cpu_epp},
            "gpu": {
                "uso_pct": gpu_pct,
                "sclk": gpu_sclk,
                "mclk": gpu_mclk,
                "fclk": gpu_fclk,
                "nivel": gpu_nivel,
                "temp": gpu_temp,
                "ppt_w": gpu_ppt_w,
                "ppfeaturemask": ppfeature,
            },
            "vram": {
                "usada_mb": vram_used_mb,
                "total_mb": vram_total_mb,
                "gtt_usada_mb": gtt_used_mb,
                "gtt_total_mb": gtt_total_mb,
                "pct": vram_pct,
            },
            "ram": {
                "usada_mb": ram_usada_mb,
                "disponible_mb": ram_disp_mb,
                "total_mb": ram_total_mb,
                "pct": ram_pct,
                "swap_usada_mb": swap_usada_mb,
                "swap_total_mb": swap_total_mb,
                "zram_mb": zram_orig_mb,
                "alerta_baja": ram_disp_mb < 3500,
                "alerta_vram": vram_pct >= 65,
            },
        },
        "salud": salud,
    }


# ── Procesos agrupados ─────────────────────────────────────────────────────
_FLATPAK_SCOPE_RE = re.compile(r"app-flatpak-([A-Za-z0-9_.-]+)-\d+\.scope")
_FLATPAK_CGROUP_RE = re.compile(r"app-flatpak-([A-Za-z0-9_.-]+)-\d+")


def _extraer_flatpak_id(texto: str) -> str:
    m = _FLATPAK_SCOPE_RE.search(texto) or _FLATPAK_CGROUP_RE.search(texto)
    return m.group(1) if m else ""


def _gid_desde_flatpak_id(app_id: str) -> str:
    low = app_id.lower()
    if low == "com.rtosta.zapzap":
        return "zapzap"
    if low == "com.spotify.client":
        return "spotify"
    return f"flatpak:{low}"


def _nombre_desde_flatpak_id(app_id: str) -> str:
    gid = _gid_desde_flatpak_id(app_id)
    if gid in GRUPOS_AMIGABLES:
        return GRUPOS_AMIGABLES[gid]
    parte = app_id.rsplit(".", 1)[-1]
    return parte.replace("_", " ").replace("-", " ").strip().title() or app_id


def _flatpak_id_de_grupo(gid: str, cgroup: str) -> str:
    fp = _extraer_flatpak_id(cgroup)
    if fp and fp.lower() != "org.vinegarhq.sober":
        return fp
    if gid.startswith("flatpak:"):
        return gid.split(":", 1)[1]
    return ""


def _scopes_usuario() -> dict[str, list[str]]:
    rc, out = _run_cmd(
        ["systemctl", "--user", "list-units", "--type=scope", "--state=running", "--no-legend", "--plain"],
        2.0,
    )
    mapa: dict[str, list[str]] = defaultdict(list)
    if rc != 0 or not out:
        return {}
    for linea in out.splitlines():
        partes = linea.split()
        unidad = partes[0] if partes else ""
        if not unidad:
            continue
        fp_id = _extraer_flatpak_id(unidad)
        if fp_id:
            if fp_id.lower() == "org.vinegarhq.sober":
                continue
            mapa[_gid_desde_flatpak_id(fp_id)].append(unidad)
        elif re.match(r"app-(?:discord|vesktop)-", unidad, re.I):
            mapa["vesktop"].append(unidad)
    return dict(mapa)


def _unidades_congeladas() -> set[str]:
    f = _congeladas_file()
    if not f.is_file():
        return set()
    return {l.strip() for l in _leer_texto(f).splitlines() if l.strip()}


def _pids_pausados_guardados() -> set[int]:
    f = _pids_pausados_file()
    if not f.is_file():
        return set()
    out = set()
    for l in _leer_texto(f).splitlines():
        l = l.strip()
        if l.isdigit():
            out.add(int(l))
    return out


def _leer_vram_proceso(pid: int) -> int:
    """Devuelve VRAM en MiB deduplicando por drm-client-id."""
    clientes: dict[str, int] = {}
    fdinfo_dir = Path(f"/proc/{pid}/fdinfo")
    try:
        entradas = list(fdinfo_dir.iterdir())
    except OSError:
        return 0
    for ent in entradas:
        try:
            txt = ent.read_text(encoding="utf-8", errors="ignore")
        except OSError:
            continue
        if "drm-memory-vram:" not in txt:
            continue
        cid = None
        val_kb = 0
        for linea in txt.splitlines():
            if linea.startswith("drm-client-id:"):
                cid = linea.split(":", 1)[1].strip()
            elif linea.startswith("drm-memory-vram:"):
                partes = linea.split(":", 1)[1].strip().split()
                if len(partes) >= 2 and partes[0].isdigit():
                    num = int(partes[0])
                    unidad = partes[1].lower()
                    val_kb = num * 1024 if unidad == "mib" else num
        if cid is not None and val_kb > 0:
            clientes[cid] = max(clientes.get(cid, 0), val_kb)
    return round(sum(clientes.values()) / 1024)


def _clasificar_proceso(comm: str, cmdline: str, cgroup: str) -> tuple[str, str]:
    c_low = comm.lower()
    cmd_low = cmdline.lower()
    cg_low = cgroup.lower()

    if "com.rtosta.zapzap" in cg_low or "zapzap" in c_low or (c_low.startswith("qtwebengine") and "zapzap" in cmd_low):
        return "zapzap", GRUPOS_AMIGABLES["zapzap"]
    if c_low.startswith("qtwebengine"):
        return "zapzap", GRUPOS_AMIGABLES["zapzap"]
    if "com.spotify.client" in cg_low or c_low == "spotify":
        return "spotify", GRUPOS_AMIGABLES["spotify"]
    if c_low in ("opera", "opera-gx", "opera_crashrepo") or "opera-gx" in cmd_low:
        return "opera", GRUPOS_AMIGABLES["opera"]
    if c_low in ("firefox", "web content", "isolated web co", "isolated web c", "webextensions", "privileged cont", "rdd process"):
        return "firefox", GRUPOS_AMIGABLES["firefox"]
    if "steamwebhelper" in c_low:
        return "steamwebhelper", GRUPOS_AMIGABLES["steamwebhelper"]
    if c_low in ("vesktop", "discord") or "app-discord-" in cg_low or "app-vesktop-" in cg_low:
        return "vesktop", GRUPOS_AMIGABLES["vesktop"]
    if c_low == "syncthing":
        return "syncthing", GRUPOS_AMIGABLES["syncthing"]
    if c_low in ("code", "code-oss"):
        return "code", GRUPOS_AMIGABLES["code"]
    if c_low == "easyeffects":
        return "easyeffects", GRUPOS_AMIGABLES["easyeffects"]
    if c_low in ("chromium", "chromium-browser"):
        return "chromium", GRUPOS_AMIGABLES["chromium"]
    if c_low in ("chrome", "google-chrome"):
        return "chrome", GRUPOS_AMIGABLES["chrome"]
    if c_low in ("brave", "brave-browser"):
        return "brave", GRUPOS_AMIGABLES["brave"]
    if c_low in ("zen", "zen-bin"):
        return "zen", GRUPOS_AMIGABLES["zen"]
    if c_low in ("telegram", "telegram-deskto", "telegram-desktop"):
        return "telegram", GRUPOS_AMIGABLES["telegram"]
    if c_low in ("obs", "obs-studio"):
        return "obs", GRUPOS_AMIGABLES["obs"]
    if c_low == "soffice.bin":
        return "libreoffice", GRUPOS_AMIGABLES["libreoffice"]
    if c_low in ("vlc", "mpv", "gimp", "blender", "obsidian", "qbittorrent", "electron", "kdeconnectd", "udiskie", "kitty", "agy"):
        return c_low, GRUPOS_AMIGABLES[c_low]
    if c_low in ("python", "python3") and "buds-tray" in cmd_low:
        return "buds-tray", GRUPOS_AMIGABLES["buds-tray"]
    if c_low in ("python", "python3") and "buds-manager" in cmd_low:
        return "buds-manager-da", GRUPOS_AMIGABLES["buds-manager-da"]
    if c_low == "buds-tray":
        return "buds-tray", GRUPOS_AMIGABLES["buds-tray"]
    if c_low == "buds-manager-da":
        return "buds-manager-da", GRUPOS_AMIGABLES["buds-manager-da"]
    fp_id = _extraer_flatpak_id(cgroup)
    if fp_id and fp_id.lower() != "org.vinegarhq.sober":
        return _gid_desde_flatpak_id(fp_id), _nombre_desde_flatpak_id(fp_id)
    return c_low, comm


_PREFIJOS_PROTEGIDOS = (
    "steam_app_",
    "gamescope",
    "wine",
    "proton",
    "xdg-desktop-",
    "gvfs",
    "at-spi",
    "steam-runtime",
    "srt-",
    "pv-",
)
_CLASE_JUEGO_RE = re.compile(r"^(?:steam_app_[0-9]+|steam_app_default|gamescope|gamescope-wl|org\.vinegarhq\.sober|[^/]+\.exe)$", re.I)


def _es_protegido(gid: str, comm: str) -> bool:
    c_low = comm.lower()
    g_low = gid.lower()
    if g_low in PROTEGIDOS or g_low.startswith(_PREFIJOS_PROTEGIDOS) or g_low.endswith(".exe"):
        return True
    if g_low != c_low and c_low in _WRAPPERS_CONTENEDOR:
        return False
    if c_low in PROTEGIDOS or c_low.startswith(_PREFIJOS_PROTEGIDOS) or c_low.endswith(".exe"):
        return True
    return False


def _pids_juego_activos() -> set[int]:
    pids: set[int] = set()
    if not shutil.which("hyprctl"):
        return pids
    addrs = {a for a in _estado_escritorio().get("juego_ventanas", "").split(",") if a}
    rc, out = _run_cmd(["hyprctl", "-j", "clients"], 1.5)
    if rc != 0 or not out:
        return pids
    try:
        ventanas = json.loads(out)
    except json.JSONDecodeError:
        return pids
    for w in ventanas:
        pid = w.get("pid")
        if not isinstance(pid, int) or pid <= 0:
            continue
        addr = str(w.get("address", ""))
        clase = str(w.get("class", ""))
        if addr in addrs or _CLASE_JUEGO_RE.match(clase):
            pids.add(pid)
    return pids


def _proceso_es_juego(pid: int, cgroup: str, pids_juego: set[int]) -> bool:
    if pid in pids_juego:
        return True
    if "org.vinegarhq.sober" in cgroup.lower():
        return True
    try:
        raw = Path(f"/proc/{pid}/environ").read_bytes()
    except OSError:
        return False
    if b"libgamemodeauto" in raw:
        return True
    padded = b"\x00" + raw + b"\x00"
    if re.search(rb"\x00(?:SteamAppId|SteamGameId|STEAM_COMPAT_APP_ID)=[1-9][0-9]*\x00", padded):
        return True
    if re.search(rb"\x00(?:HEROIC_APP_NAME|LUTRIS_GAME_UUID)=[^\x00]", padded):
        return True
    return False


def listar_procesos() -> tuple[list[dict], dict]:
    mi_uid = os.getuid()
    scopes = _scopes_usuario()
    congeladas = _unidades_congeladas()
    pausados_guardados = _pids_pausados_guardados()
    pids_juego = _pids_juego_activos()
    grupos: dict[str, dict] = {}

    for entry in os.scandir("/proc"):
        if not entry.name.isdigit():
            continue
        pid = int(entry.name)
        try:
            st_stat = os.stat(entry.path)
            if st_stat.st_uid != mi_uid:
                continue
            comm = _leer_texto(Path(entry.path) / "comm")
            if not comm:
                continue
            cmdline = _leer_texto(Path(entry.path) / "cmdline").replace("\x00", " ")
            cgroup = _leer_texto(Path(entry.path) / "cgroup")
            stat_txt = _leer_texto(Path(entry.path) / "stat")
            rss_kb = 0
            for l in _leer_texto(Path(entry.path) / "status").splitlines():
                if l.startswith("VmRSS:"):
                    parts = l.split()
                    if len(parts) >= 2 and parts[1].isdigit():
                        rss_kb = int(parts[1])
                    break
        except OSError:
            continue

        # Parsear estado y nice desde /proc/<pid>/stat tras el último ')'
        estado_proc = "S"
        nice = 0
        rparen = stat_txt.rfind(")")
        if rparen != -1:
            campos = stat_txt[rparen + 2:].split()
            if len(campos) > 16:
                estado_proc = campos[0]
                try:
                    nice = int(campos[16])
                except ValueError:
                    nice = 0

        vram_mb = _leer_vram_proceso(pid)
        gid, nombre = _clasificar_proceso(comm, cmdline, cgroup)
        flatpak_id = _flatpak_id_de_grupo(gid, cgroup)
        protegido = _es_protegido(gid, comm)
        es_juego = gid.endswith(".exe") or comm.lower().endswith(".exe") or gid in ("gamescope", "gamescope-wl", "sober")
        if _proceso_es_juego(pid, cgroup, pids_juego):
            protegido = True
            es_juego = True
        if gid not in grupos:
            scope_lista = list(scopes.get(gid, []))
            grupos[gid] = {
                "id": gid,
                "nombre": nombre,
                "pids": [],
                "num_procesos": 0,
                "ram_kb": 0,
                "vram_mb": 0,
                "nice": nice,
                "pausado": False,
                "protegido": protegido,
                "solo_manual": gid in SOLO_MANUAL,
                "es_juego": es_juego,
                "flatpak_id": flatpak_id,
                "scopes": scope_lista,
                "scope": scope_lista[0] if scope_lista else "",
                "servicio": "syncthing.service" if gid == "syncthing" else ("buds-tray.service" if gid == "buds-tray" else ("buds-manager-daemon.service" if gid == "buds-manager-da" else "")),
            }
        g = grupos[gid]
        if protegido:
            g["protegido"] = True
        if es_juego:
            g["es_juego"] = True
        if flatpak_id and not g["flatpak_id"]:
            g["flatpak_id"] = flatpak_id
        g["pids"].append(pid)
        g["num_procesos"] += 1
        g["ram_kb"] += rss_kb
        g["vram_mb"] += vram_mb
        g["nice"] = min(g["nice"], nice)
        if estado_proc == "T" or pid in pausados_guardados:
            g["pausado"] = True

    lista: list[dict] = []
    rec_ram = 0
    rec_vram = 0
    num_rec = 0
    num_pausados = 0
    num_cerrables = 0
    for g in grupos.values():
        ram_mb = round(g.pop("ram_kb") / 1024)
        g["ram_mb"] = ram_mb
        scopes_g = g.get("scopes") or ([g["scope"]] if g.get("scope") else [])
        if any(sc in congeladas for sc in scopes_g) or (g["servicio"] and g["servicio"] in congeladas):
            g["pausado"] = True
        if g["servicio"] and not g["pausado"]:
            rc, st = _run_cmd(["systemctl", "--user", "is-active", g["servicio"]], 1.0)
            if rc != 0 or st != "active":
                g["servicio"] = ""
        if g["es_juego"]:
            g["categoria"] = "juego"
        elif g["protegido"]:
            g["categoria"] = "sistema"
        elif g["solo_manual"]:
            g["categoria"] = "manual"
        else:
            g["categoria"] = "app"
        g["recomendado"] = (not g["protegido"]) and (not g["solo_manual"]) and (ram_mb >= 150 or g["vram_mb"] >= 40)
        g["puede_cerrar"] = (not g["protegido"]) and g["id"] not in ("steamwebhelper", "easyeffects")
        if g["pausado"]:
            num_pausados += 1
        if g["recomendado"] and not g["pausado"]:
            rec_ram += ram_mb
            rec_vram += g["vram_mb"]
            num_rec += 1
        if ram_mb >= 15 or g["vram_mb"] >= 10 or g["pausado"] or g["id"] in GRUPOS_AMIGABLES or bool(g["flatpak_id"]):
            if g["puede_cerrar"]:
                num_cerrables += 1
            lista.append(g)

    lista.sort(key=lambda x: (x["ram_mb"] + x["vram_mb"] * 2, x["ram_mb"]), reverse=True)
    resumen = {
        "recuperable_ram_mb": rec_ram,
        "recuperable_vram_mb": rec_vram,
        "num_recomendados": num_rec,
        "num_pausados": num_pausados,
        "num_cerrables": num_cerrables,
    }
    return lista, resumen


# ── Biblioteca de juegos ───────────────────────────────────────────────────
def _buscar_portada(steam_dir: Path, appid: str) -> str:
    base = steam_dir / "appcache" / "librarycache" / appid
    if not base.is_dir():
        return ""
    preferencias = ("header.jpg", "library_header.jpg", "library_600x900.jpg")
    for nombre in preferencias:
        p = base / nombre
        if p.is_file():
            return str(p)
    for sub in base.iterdir():
        if sub.is_dir():
            for nombre in preferencias:
                p = sub / nombre
                if p.is_file():
                    return str(p)
    return ""


def _parsear_launch_options(opts: str) -> dict[str, str]:
    res: dict[str, str] = {}
    for m in re.finditer(r"\b(FSR_RES|FSR_FPS|FSR_OVERLAY|FSR_HUD|FSR_VRR|FSR_SHARPNESS)=([^\s\"']+)", opts):
        res[m.group(1)] = m.group(2)
    return res


def listar_juegos(prefs: dict[str, str]) -> list[dict]:
    steam_dir = Path.home() / ".local/share/Steam"
    juegos: list[dict] = []
    bibliotecas: set[Path] = set()
    if steam_dir.is_dir():
        bibliotecas.add(steam_dir.resolve())
        lib_vdf = steam_dir / "steamapps/libraryfolders.vdf"
        if lib_vdf.is_file():
            try:
                datos = _analizar_vdf(lib_vdf.read_text(encoding="utf-8", errors="ignore")).get("libraryfolders", {})
                for info in datos.values():
                    if isinstance(info, dict) and "path" in info:
                        bibliotecas.add(Path(info["path"]).resolve())
            except (OSError, ValueError):
                pass

    apps_meta: dict[str, dict] = {}
    for lc in sorted((steam_dir / "userdata").glob("*/config/localconfig.vdf")):
        try:
            nodo = _analizar_vdf(lc.read_text(encoding="utf-8", errors="ignore"))
            apps = nodo["UserLocalConfigStore"]["Software"]["Valve"]["Steam"]["apps"]
            if isinstance(apps, dict):
                apps_meta.update(apps)
        except (OSError, ValueError, KeyError, TypeError):
            pass

    vistos: set[str] = set()
    for bib in sorted(bibliotecas):
        for man in sorted((bib / "steamapps").glob("appmanifest_*.acf")):
            try:
                st = _analizar_vdf(man.read_text(encoding="utf-8", errors="ignore"))["AppState"]
            except (OSError, ValueError, KeyError):
                continue
            appid = str(st.get("appid", ""))
            nombre = str(st.get("name", ""))
            flags = int(str(st.get("StateFlags", "0"))) if str(st.get("StateFlags", "0")).isdigit() else 0
            if not re.fullmatch(r"[1-9][0-9]*", appid) or appid in vistos:
                continue
            if HERRAMIENTAS_STEAM.match(nombre) or not (flags & 4):
                continue
            vistos.add(appid)
            size_bytes = int(str(st.get("SizeOnDisk", "0"))) if str(st.get("SizeOnDisk", "0")).isdigit() else 0
            meta = apps_meta.get(appid, {}) if isinstance(apps_meta.get(appid), dict) else {}
            playtime_min = int(str(meta.get("Playtime", "0"))) if str(meta.get("Playtime", "0")).isdigit() else 0
            last_played = int(str(meta.get("LastPlayed", "0"))) if str(meta.get("LastPlayed", "0")).isdigit() else 0
            launch_opts = str(meta.get("LaunchOptions", ""))
            opts_launch = _parsear_launch_options(launch_opts)
            override_path = _juegos_env_dir() / f"{appid}.env"
            override = _leer_kv(override_path)

            perfil = {
                "FSR_RES": override.get("FSR_RES") or opts_launch.get("FSR_RES") or prefs.get("FSR_RES", "1280x720"),
                "FSR_FPS": override.get("FSR_FPS") or opts_launch.get("FSR_FPS") or prefs.get("FSR_FPS", "0"),
                "FSR_OVERLAY": override.get("FSR_OVERLAY") or opts_launch.get("FSR_OVERLAY") or prefs.get("FSR_OVERLAY", "1"),
                "FSR_HUD": override.get("FSR_HUD") or opts_launch.get("FSR_HUD") or prefs.get("FSR_HUD", "0"),
                "FSR_VRR": override.get("FSR_VRR") or opts_launch.get("FSR_VRR") or prefs.get("FSR_VRR", "auto"),
                "FSR_SHARPNESS": override.get("FSR_SHARPNESS", prefs.get("FSR_SHARPNESS", "")),
            }
            juegos.append({
                "id": appid,
                "appid": appid,
                "nombre": nombre,
                "plataforma": "Steam",
                "portada": _buscar_portada(steam_dir, appid),
                "horas": round(playtime_min / 60.0, 1),
                "ultimo_uso": last_played,
                "tamano_gb": round(size_bytes / (1024 ** 3), 1),
                "perfil": perfil,
                "personalizado": override_path.is_file(),
                "launch_options": launch_opts,
            })

    # Detectar Roblox (Sober) por Flatpak si está instalado
    sober_ok = Path.home().joinpath(".var/app/org.vinegarhq.Sober").exists()
    if not sober_ok and shutil.which("flatpak"):
        rc, _ = _run_cmd(["flatpak", "info", "org.vinegarhq.Sober"], 1.5)
        sober_ok = rc == 0
    if sober_ok:
        override_path = _juegos_env_dir() / "sober.env"
        override = _leer_kv(override_path)
        juegos.append({
            "id": "flatpak:org.vinegarhq.Sober",
            "appid": "sober",
            "nombre": "Roblox (Sober)",
            "plataforma": "Flatpak",
            "portada": "",
            "horas": 0.0,
            "ultimo_uso": 0,
            "tamano_gb": 0.0,
            "perfil": {
                "FSR_RES": override.get("FSR_RES", "native"),
                "FSR_FPS": override.get("FSR_FPS", "0"),
                "FSR_OVERLAY": "0",
                "FSR_HUD": override.get("FSR_HUD", "0"),
                "FSR_VRR": override.get("FSR_VRR", "auto"),
                "FSR_SHARPNESS": "",
            },
            "personalizado": override_path.is_file(),
            "launch_options": "",
        })

    juegos.sort(key=lambda j: (j["ultimo_uso"], j["horas"]), reverse=True)
    return juegos


# ── Acciones sobre procesos y modo juego ───────────────────────────────────
def _audio_reproduciendo(gid: str) -> bool:
    if gid == "spotify":
        _, st = _run_cmd(["playerctl", "-p", "spotify", "status"], 1.0)
        return st == "Playing"
    if gid in ("opera", "firefox"):
        _, st = _run_cmd(["playerctl", "-p", "chromium,firefox,opera", "status"], 1.0)
        return st == "Playing"
    return False


def _anadir_linea_unica(ruta: Path, linea: str) -> None:
    ruta.parent.mkdir(parents=True, exist_ok=True)
    actuales = set()
    if ruta.is_file():
        actuales = {l.strip() for l in _leer_texto(ruta).splitlines() if l.strip()}
    if linea not in actuales:
        actuales.add(linea)
        _escribir_atomico(ruta, "\n".join(sorted(actuales)) + "\n", 0o600)


def _quitar_lineas(ruta: Path, quitar: set[str]) -> None:
    if not ruta.is_file():
        return
    restantes = [l.strip() for l in _leer_texto(ruta).splitlines() if l.strip() and l.strip() not in quitar]
    if restantes:
        _escribir_atomico(ruta, "\n".join(restantes) + "\n", 0o600)
    else:
        ruta.unlink(missing_ok=True)


def _unidades_grupo(g: dict) -> list[str]:
    unidades: list[str] = []
    serv = g.get("servicio") or ""
    if serv:
        unidades.append(serv)
    scopes_g = g.get("scopes")
    if isinstance(scopes_g, list):
        for s in scopes_g:
            if s and s not in unidades:
                unidades.append(s)
    scope_u = g.get("scope") or ""
    if scope_u and scope_u not in unidades:
        unidades.append(scope_u)
    return unidades


def _pids_vivos(pids: list[int]) -> list[int]:
    vivos: list[int] = []
    for pid in pids:
        try:
            os.kill(pid, 0)
            vivos.append(pid)
        except ProcessLookupError:
            continue
        except PermissionError:
            vivos.append(pid)
        except OSError:
            continue
    return vivos


def _esperar_salida(pids: list[int], max_s: float = 0.8) -> list[int]:
    fin = time.monotonic() + max_s
    vivos = _pids_vivos(pids)
    while vivos and time.monotonic() < fin:
        time.sleep(0.1)
        vivos = _pids_vivos(vivos)
    return vivos


def _pausar_grupo(g: dict) -> tuple[bool, str]:
    if g["protegido"]:
        return False, f"{g['nombre']} está protegido para no romper el escritorio o el juego."
    unidades = _unidades_grupo(g)
    congeladas_ok = 0
    for unidad in unidades:
        rc, _ = _run_cmd(["systemctl", "--user", "freeze", unidad], 2.5)
        if rc == 0:
            _anadir_linea_unica(_congeladas_file(), unidad)
            congeladas_ok += 1
    if congeladas_ok > 0 and congeladas_ok == len(unidades):
        etiqueta = "unidad congelada" if congeladas_ok == 1 else f"{congeladas_ok} unidades congeladas"
        return True, f"{g['nombre']} pausado ({etiqueta})."
    ok = 0
    for pid in g["pids"]:
        try:
            os.kill(pid, signal.SIGSTOP)
            _anadir_linea_unica(_pids_pausados_file(), str(pid))
            ok += 1
        except OSError:
            pass
    if congeladas_ok > 0 or ok > 0:
        return True, f"{g['nombre']} pausado ({ok} procesos, {congeladas_ok} unidades)."
    return False, f"No se pudo pausar {g['nombre']}."


def _reanudar_grupo(g: dict) -> tuple[bool, str]:
    unidades = _unidades_grupo(g)
    for unidad in unidades:
        _run_cmd(["systemctl", "--user", "thaw", unidad], 2.5)
    if unidades:
        _quitar_lineas(_congeladas_file(), set(unidades))
    quitar = set()
    for pid in g["pids"]:
        quitar.add(str(pid))
        try:
            os.kill(pid, signal.SIGCONT)
        except OSError:
            pass
    _quitar_lineas(_pids_pausados_file(), quitar)
    return True, f"{g['nombre']} reanudado."


def _cerrar_grupo(g: dict, forzar: bool = False) -> tuple[bool, str]:
    if g["protegido"] or not g.get("puede_cerrar", True):
        return False, f"{g['nombre']} está protegido y no se puede cerrar desde aquí."
    # Primero descongelar si estaba pausado para que pueda atender SIGTERM limpiamente
    if g.get("pausado"):
        _reanudar_grupo(g)
    unidades = _unidades_grupo(g)
    unidades_ok = 0
    for unidad in unidades:
        rc, _ = _run_cmd(["systemctl", "--user", "stop", unidad], 4.0)
        if rc == 0:
            unidades_ok += 1
    senial = signal.SIGKILL if forzar else signal.SIGTERM
    pids = list(g.get("pids", []))
    enviados = 0
    for pid in pids:
        try:
            os.kill(pid, senial)
            enviados += 1
        except OSError:
            pass
    vivos = _esperar_salida(pids, 0.8 if not forzar else 0.5)
    fp_id = g.get("flatpak_id") or ""
    fp_kill_usado = False
    if vivos and fp_id and shutil.which("flatpak"):
        rc_fp, _ = _run_cmd(["flatpak", "kill", fp_id], 3.0)
        fp_kill_usado = rc_fp == 0
        vivos = _esperar_salida(vivos, 0.4)
    if vivos and forzar:
        for pid in vivos:
            try:
                os.kill(pid, signal.SIGKILL)
            except OSError:
                pass
        vivos = _esperar_salida(vivos, 0.3)
    if not vivos and (unidades_ok > 0 or enviados > 0 or fp_kill_usado):
        modo_txt = " (forzado)" if forzar else ""
        return True, f"{g['nombre']} cerrado{modo_txt} (memoria liberada)."
    if unidades_ok > 0 or enviados > 0 or fp_kill_usado:
        if vivos:
            return True, f"Cierre enviado a {g['nombre']}, quedan {len(vivos)} proc activos (usa Forzar si persiste)."
        return True, f"{g['nombre']} cerrado (memoria liberada)."
    return False, f"No se pudo cerrar {g['nombre']}."


def _reanudar_todos() -> int:
    count = 0
    cong = _unidades_congeladas()
    for u in sorted(cong):
        _run_cmd(["systemctl", "--user", "thaw", u], 2.5)
        count += 1
    _congeladas_file().unlink(missing_ok=True)
    for pid in sorted(_pids_pausados_guardados()):
        try:
            os.kill(pid, signal.SIGCONT)
            count += 1
        except OSError:
            pass
    _pids_pausados_file().unlink(missing_ok=True)
    return count


def _estado_completo(mensaje: str = "") -> dict:
    prefs = cargar_prefs()
    datos = telemetria()
    procesos, resumen_procesos = listar_procesos()
    juegos = listar_juegos(prefs)
    datos.update({
        "procesos": procesos,
        "resumen_procesos": resumen_procesos,
        "juegos": juegos,
        "prefs": prefs,
        "preset_actual": _preset_actual(prefs),
        "mensaje": mensaje,
    })
    return datos


def _hypr_juego(modo: str) -> None:
    if modo == "alternar":
        _run_cmd(["hyprctl", "dispatch", "modo_juego.alternar() or hl.dsp.no_op()"], 2.0)
    else:
        _run_cmd(["hyprctl", "dispatch", f'escritorio.juego("{modo}") or hl.dsp.no_op()'], 2.0)
    time.sleep(0.25)


def _energia_script(accion: str) -> None:
    script = Path.home() / ".config/hypr/scripts/juego-energia.sh"
    if script.is_file():
        _run_cmd([str(script), accion, "escritorio"], 5.0)


def _hay_ventanas_juego() -> bool:
    return bool(_estado_escritorio().get("juego_ventanas", "").strip())


def _nombre_steam_appid(appid: str) -> str:
    steam_dir = Path.home() / ".local/share/Steam"
    man = steam_dir / "steamapps" / f"appmanifest_{appid}.acf"
    if man.is_file():
        try:
            st = _analizar_vdf(man.read_text(encoding="utf-8", errors="ignore"))["AppState"]
            nombre = str(st.get("name", "")).strip()
            if nombre:
                return nombre
        except (OSError, ValueError, KeyError):
            pass
    return ""


def _nombre_juego_activo() -> str:
    addrs = {a for a in _estado_escritorio().get("juego_ventanas", "").split(",") if a}
    if not shutil.which("hyprctl"):
        return "Juego detectado"
    rc, out = _run_cmd(["hyprctl", "-j", "clients"], 1.5)
    if rc != 0 or not out:
        return "Juego detectado"
    try:
        ventanas = json.loads(out)
    except json.JSONDecodeError:
        return "Juego detectado"
    genericos = {"", "gamescope", "wine", "proton", "steam_app_default"}
    for w in ventanas:
        addr = str(w.get("address", ""))
        clase = str(w.get("class", ""))
        titulo = str(w.get("title", "")).strip()
        if addrs and addr not in addrs:
            continue
        if not addrs and not _CLASE_JUEGO_RE.match(clase):
            continue
        m = re.fullmatch(r"steam_app_([1-9][0-9]*)", clase, re.I)
        if m:
            nombre_steam = _nombre_steam_appid(m.group(1))
            if nombre_steam:
                return nombre_steam
        if clase.lower() == "org.vinegarhq.sober":
            return "Roblox (Sober)"
        if titulo.lower() not in genericos:
            return titulo
        if clase:
            return clase
    return "Juego detectado"


def _apps_cerrables_auto(procesos: list[dict]) -> tuple[list[dict], list[dict], bool]:
    spotify_sonando = _audio_reproduciendo("spotify")
    cerrables: list[dict] = []
    pausables_extra: list[dict] = []
    for g in procesos:
        if g["protegido"] or g.get("solo_manual", False):
            continue
        if not g.get("puede_cerrar", False):
            continue
        if g["id"] in ("syncthing", "easyeffects", "steamwebhelper"):
            continue
        if g["id"] == "spotify" and spotify_sonando:
            continue
        if g["ram_mb"] >= 80 or g["vram_mb"] >= 20 or g["id"] in GRUPOS_AMIGABLES:
            cerrables.append(g)
    return cerrables, pausables_extra, spotify_sonando


def _aviso_inicio() -> dict:
    procesos, _ = listar_procesos()
    cerrables, pausables_extra, spotify_sonando = _apps_cerrables_auto(procesos)
    rc_pp, perfil_pp = _run_cmd(["powerprofilesctl", "get"], 1.5)
    perfil_pp = perfil_pp if rc_pp == 0 and perfil_pp else "n/d"
    gpu_dev = _gpu_card()
    gpu_nivel = _leer_texto(gpu_dev / "power_dpm_force_performance_level") if gpu_dev else "n/d"
    potencia = _leer_kv(Path("/run/juego-potencia.estado"))
    cargador, _ = _bateria_info()
    return {
        "juego_nombre": _nombre_juego_activo(),
        "energia_perfil": perfil_pp,
        "gpu_nivel": gpu_nivel or "n/d",
        "scx_modo": potencia.get("scx_modo", "n/d"),
        "cargador": cargador,
        "spotify_sonando": spotify_sonando,
        "cerrables": [
            {
                "id": g["id"],
                "nombre": g["nombre"],
                "ram_mb": g["ram_mb"],
                "vram_mb": g["vram_mb"],
                "num_procesos": g["num_procesos"],
            }
            for g in cerrables
        ],
        "pausables_extra": [
            {
                "id": g["id"],
                "nombre": g["nombre"],
                "ram_mb": g["ram_mb"],
                "vram_mb": g["vram_mb"],
            }
            for g in pausables_extra
        ],
        "total_ram_mb": sum(g["ram_mb"] for g in cerrables),
        "total_vram_mb": sum(g["vram_mb"] for g in cerrables),
        "extra_ram_mb": sum(g["ram_mb"] for g in pausables_extra),
        "extra_vram_mb": sum(g["vram_mb"] for g in pausables_extra),
    }


def _parse_kv_args(pares: list[str]) -> dict[str, str]:
    salida: dict[str, str] = {}
    for item in pares:
        raw = item[2:] if item.startswith("--") else item
        if "=" not in raw:
            raise ValueError(f"Argumento inválido: {item} (usa --clave=valor)")
        k, v = raw.split("=", 1)
        salida[k.strip()] = v.strip()
    return salida


# ── CLI ────────────────────────────────────────────────────────────────────
def main() -> int:
    parser = argparse.ArgumentParser(description="Backend del panel Modo Juego de ORION")
    sub = parser.add_subparsers(dest="cmd", required=True)

    sub.add_parser("estado")
    sub.add_parser("alternar")
    sub.add_parser("activar")
    sub.add_parser("desactivar")
    sub.add_parser("turbo")
    sub.add_parser("restaurar")
    sub.add_parser("pausar-pesados")
    sub.add_parser("cerrar-pesados")
    sub.add_parser("reanudar-todos")
    sub.add_parser("aviso-inicio")
    sub.add_parser("cerrar-optimizar")
    sub.add_parser("optimizar-silencioso")

    p_lote = sub.add_parser("cerrar-lote")
    p_lote.add_argument("grupo_ids", nargs="+")
    p_lote.add_argument("--forzar", action="store_true")

    p_proc = sub.add_parser("proceso")
    p_proc.add_argument("accion", choices=("pausar", "reanudar", "cerrar", "forzar"))
    p_proc.add_argument("grupo_id")

    p_ener = sub.add_parser("energia")
    p_ener.add_argument("perfil", choices=("performance", "balanced", "power-saver"))

    p_pre = sub.add_parser("preset")
    p_pre.add_argument("nombre", choices=tuple(PRESETS.keys()))

    p_prefs = sub.add_parser("prefs")
    p_prefs.add_argument("accion", choices=("guardar", "leer"))
    p_prefs.add_argument("valores", nargs="*")

    p_juego = sub.add_parser("juego")
    p_juego.add_argument("accion", choices=("guardar", "reset"))
    p_juego.add_argument("appid")
    p_juego.add_argument("valores", nargs="*")

    p_lanzar = sub.add_parser("lanzar")
    p_lanzar.add_argument("juego_id")
    p_lanzar.add_argument("--turbo", action="store_true")

    args = parser.parse_args()

    try:
        if args.cmd == "estado":
            print(json.dumps(_estado_completo()))
            return 0

        if args.cmd == "alternar":
            _hypr_juego("alternar")
            est = _estado_completo("Modo Juego alternado.")
            print(json.dumps(est))
            return 0

        if args.cmd == "activar":
            _hypr_juego("si")
            print(json.dumps(_estado_completo("Modo Juego activado.")))
            return 0

        if args.cmd == "desactivar":
            _hypr_juego("no" if _hay_ventanas_juego() else "automatico")
            print(json.dumps(_estado_completo("Modo Juego desactivado.")))
            return 0

        if args.cmd == "aviso-inicio":
            print(json.dumps(_aviso_inicio()))
            return 0

        if args.cmd == "cerrar-optimizar":
            procesos, _ = listar_procesos()
            cerrables, pausables_extra, _ = _apps_cerrables_auto(procesos)
            cerrados = []
            ram_lib = 0
            vram_lib = 0
            for g in cerrables:
                ok, _ = _cerrar_grupo(g)
                if ok:
                    cerrados.append(g["nombre"])
                    ram_lib += g["ram_mb"]
                    vram_lib += g["vram_mb"]
            pausados = []
            for g in pausables_extra:
                ok, _ = _pausar_grupo(g)
                if ok:
                    pausados.append(g["nombre"])
                    ram_lib += g["ram_mb"]
                    vram_lib += g["vram_mb"]
            _run_cmd(["powerprofilesctl", "set", "performance"], 2.0)
            _energia_script("priorizar")
            msg = f"PC optimizado al máximo: {len(cerrados)} cerradas" + (f", {len(pausados)} pausadas" if pausados else "") + "."
            print(json.dumps({
                "cerrados": cerrados,
                "pausados": pausados,
                "ram_liberada_mb": ram_lib,
                "vram_liberada_mb": vram_lib,
                "mensaje": msg,
            }))
            return 0

        if args.cmd == "optimizar-silencioso":
            procesos, _ = listar_procesos()
            _, pausables_extra, _ = _apps_cerrables_auto(procesos)
            pausados = []
            for g in pausables_extra:
                ok, _ = _pausar_grupo(g)
                if ok:
                    pausados.append(g["nombre"])
            _energia_script("priorizar")
            msg = "Modo Juego activo · PC optimizado" + (f" ({', '.join(pausados)} pausado)" if pausados else "") + "."
            print(json.dumps({
                "pausados": pausados,
                "mensaje": msg,
            }))
            return 0

        if args.cmd == "turbo":
            _hypr_juego("si")
            _energia_script("inicio")
            procesos, _ = listar_procesos()
            liberados = []
            for g in procesos:
                if g["recomendado"] and not g["pausado"] and not _audio_reproduciendo(g["id"]):
                    ok, _ = _pausar_grupo(g)
                    if ok:
                        liberados.append(g["nombre"])
            msg = f"Turbo activo: {len(liberados)} apps pesadas pausadas." if liberados else "Turbo activo (sin apps pesadas pendientes)."
            est = _estado_completo(msg)
            est["liberados"] = liberados
            print(json.dumps(est))
            return 0

        if args.cmd == "restaurar":
            _energia_script("descongelar")
            n = _reanudar_todos()
            _hypr_juego("no" if _hay_ventanas_juego() else "automatico")
            print(json.dumps(_estado_completo(f"Sistema restaurado ({n} elementos reanudados).")))
            return 0

        if args.cmd == "pausar-pesados":
            procesos, _ = listar_procesos()
            pausados = []
            for g in procesos:
                if g["recomendado"] and not g["pausado"] and not _audio_reproduciendo(g["id"]):
                    ok, _ = _pausar_grupo(g)
                    if ok:
                        pausados.append(g["nombre"])
            msg = f"Pausadas {len(pausados)} apps pesadas." if pausados else "No había apps pesadas seguras por pausar."
            print(json.dumps(_estado_completo(msg)))
            return 0

        if args.cmd == "cerrar-pesados":
            procesos, _ = listar_procesos()
            cerrados = []
            ram_lib = 0
            for g in procesos:
                if (
                    g["recomendado"]
                    and not g.get("solo_manual", False)
                    and g.get("puede_cerrar", False)
                    and not _audio_reproduciendo(g["id"])
                ):
                    ok, _ = _cerrar_grupo(g)
                    if ok:
                        cerrados.append(g["nombre"])
                        ram_lib += g["ram_mb"]
            msg = (
                f"Cerradas {len(cerrados)} apps pesadas (~{ram_lib} MiB liberados)."
                if cerrados
                else "No había apps pesadas seguras por cerrar."
            )
            est = _estado_completo(msg)
            est["cerrados"] = cerrados
            print(json.dumps(est))
            return 0

        if args.cmd == "cerrar-lote":
            procesos, _ = listar_procesos()
            mapa = {g["id"]: g for g in procesos}
            cerrados = []
            omitidos = []
            ram_lib = 0
            vistos: set[str] = set()
            for gid in args.grupo_ids:
                if gid in vistos:
                    continue
                vistos.add(gid)
                grupo = mapa.get(gid)
                if not grupo:
                    omitidos.append(gid)
                    continue
                ok, _ = _cerrar_grupo(grupo, forzar=args.forzar)
                if ok:
                    cerrados.append(grupo["nombre"])
                    ram_lib += grupo["ram_mb"]
                else:
                    omitidos.append(grupo["nombre"])
            if not cerrados:
                print(json.dumps({"error": "No se pudo cerrar ninguno de los procesos seleccionados."}), file=sys.stderr)
                return 1
            extra = f" ({len(omitidos)} omitidos)" if omitidos else ""
            msg = f"Cerradas {len(cerrados)} apps (~{ram_lib} MiB liberados){extra}."
            est = _estado_completo(msg)
            est["cerrados"] = cerrados
            est["omitidos"] = omitidos
            print(json.dumps(est))
            return 0

        if args.cmd == "reanudar-todos":
            _energia_script("descongelar")
            n = _reanudar_todos()
            print(json.dumps(_estado_completo(f"Reanudados {n} procesos/servicios.")))
            return 0

        if args.cmd == "proceso":
            procesos, _ = listar_procesos()
            grupo = next((g for g in procesos if g["id"] == args.grupo_id), None)
            if not grupo:
                print(json.dumps({"error": f"No se encontró el grupo '{args.grupo_id}'."}), file=sys.stderr)
                return 1
            if args.accion == "pausar":
                ok, msg = _pausar_grupo(grupo)
            elif args.accion == "reanudar":
                ok, msg = _reanudar_grupo(grupo)
            elif args.accion == "forzar":
                ok, msg = _cerrar_grupo(grupo, forzar=True)
            else:
                ok, msg = _cerrar_grupo(grupo, forzar=False)
            if not ok:
                print(json.dumps({"error": msg}), file=sys.stderr)
                return 1
            print(json.dumps(_estado_completo(msg)))
            return 0

        if args.cmd == "energia":
            rc, _ = _run_cmd(["powerprofilesctl", "set", args.perfil], 3.0)
            if rc != 0:
                print(json.dumps({"error": "No se pudo cambiar el perfil de energía."}), file=sys.stderr)
                return 1
            print(json.dumps(_estado_completo(f"Perfil de energía: {args.perfil}.")))
            return 0

        if args.cmd == "preset":
            guardar_prefs(PRESETS[args.nombre])
            etiquetas = {
                "max_fps": "Máx. FPS (540p · sin Overlay)",
                "equilibrado": "Equilibrado (720p · FSR)",
                "nativo": "Nativo (1080p)",
                "fresco": "Fresco (720p · 40 FPS)",
            }
            print(json.dumps(_estado_completo(f"Preset aplicado: {etiquetas[args.nombre]}.")))
            return 0

        if args.cmd == "prefs":
            if args.accion == "leer":
                print(json.dumps(cargar_prefs()))
                return 0
            cambios = _parse_kv_args(args.valores)
            guardar_prefs(cambios)
            print(json.dumps(_estado_completo("Preferencias guardadas.")))
            return 0

        if args.cmd == "juego":
            appid = args.appid
            if not re.fullmatch(r"[1-9][0-9]*|sober", appid):
                raise ValueError("Identificador de juego no válido.")
            ruta = _juegos_env_dir() / f"{appid}.env"
            if args.accion == "reset":
                ruta.unlink(missing_ok=True)
                print(json.dumps(_estado_completo("Perfil del juego restablecido.")))
                return 0
            raw = _parse_kv_args(args.valores)
            mapa_alias = {
                "res": "FSR_RES",
                "fps": "FSR_FPS",
                "overlay": "FSR_OVERLAY",
                "hud": "FSR_HUD",
                "vrr": "FSR_VRR",
                "sharpness": "FSR_SHARPNESS",
            }
            datos: dict[str, str] = {}
            for k, v in raw.items():
                clave = mapa_alias.get(k.lower(), k.upper())
                if clave not in CLAVES_JUEGO:
                    raise ValueError(f"Ajuste de juego no permitido: {k}")
                datos[clave] = _validar_valor(clave, v)
            _escribir_env(ruta, datos, CLAVES_JUEGO)
            print(json.dumps(_estado_completo("Perfil del juego guardado (se aplica al próximo arranque).")))
            return 0

        if args.cmd == "lanzar":
            if args.turbo:
                _hypr_juego("si")
                _energia_script("inicio")
                procesos, _ = listar_procesos()
                for g in procesos:
                    if g["recomendado"] and not g["pausado"] and not _audio_reproduciendo(g["id"]):
                        _pausar_grupo(g)
            jid = args.juego_id
            if jid == "flatpak:org.vinegarhq.Sober":
                cmd = ["gamemoderun", "flatpak", "run", "org.vinegarhq.Sober"]
            elif re.fullmatch(r"[1-9][0-9]*", jid):
                cmd = ["steam", "-applaunch", jid]
            else:
                raise ValueError("Identificador de juego no válido.")
            subprocess.Popen(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
            print(json.dumps(_estado_completo("Lanzando juego…")))
            return 0

    except ValueError as err:
        print(json.dumps({"error": str(err)}), file=sys.stderr)
        return 1
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
