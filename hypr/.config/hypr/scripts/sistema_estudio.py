#!/usr/bin/env python3
"""Backend modular de Sistema, Procesos, Servicios y Arranque para SistemaEstudio.qml.

Cero valores hardcodeados: lee dinámicamente /proc, /sys/class/hwmon,
/sys/class/power_supply, /sys/class/drm, powerprofilesctl, hyprctl, systemctl y journalctl.

Comandos:
  watch                                          Stream JSON cada 1.5 s (solo con panel abierto)
  snapshot                                       Una sola lectura JSON de rendimiento/sensores
  set-perfil <power-saver|balanced|performance>  Cambia el perfil energético
  procesos [--orden cpu|ram] [--solo-usuario] [--filtro texto]
  accion-proceso <pid> <pausar|reanudar|terminar|matar> [--dry-run]
  servicios                                      Lista servicios systemd (usuario y sistema, failed primero)
  servicio-log <user|system> <unidad>            Últimas 30 líneas de journalctl
  servicio-accion <user|system> <unidad> <start|stop|restart> [--dry-run]
  arranque                                       systemd-analyze time/blame + servicios habilitados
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
import threading
import time
from pathlib import Path

PR_SET_PDEATHSIG = 1
UNIT_RE = re.compile(r"^[A-Za-z0-9@_.:-]+$")
PERFILES_VALIDOS = {"power-saver", "balanced", "performance"}

PROCESOS_PROTEGIDOS = {
    "hyprland", "qs", "quickshell", "systemd", "systemd-logind",
    "systemd-journald", "systemd-udevd", "systemd-resolved",
    "dbus-daemon", "dbus-broker", "pipewire", "pipewire-pulse",
    "wireplumber", "sddm", "login", "polkitd", "xdg-desktop-portal",
    "xdg-desktop-portal-hyprland", "xdg-desktop-portal-gtk", "earlyoom",
}

_CANCEL = threading.Event()
_PROC_LOCK = threading.Lock()
_ACTIVE_PROCS: set[subprocess.Popen] = set()


def _set_pdeathsig() -> None:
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


def _run(cmd: list[str], timeout: float = 8.0, env_c: bool = True) -> tuple[int, str, str]:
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
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
        with _PROC_LOCK:
            _ACTIVE_PROCS.add(proc)
        out, err = proc.communicate(timeout=timeout)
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


def _leer_txt(p: Path) -> str:
    try:
        return p.read_text(encoding="utf-8", errors="ignore").strip()
    except OSError:
        return ""


def _leer_cpu_tiempos(proc_root: Path = Path("/proc")) -> dict[str, tuple[int, int]]:
    tiempos: dict[str, tuple[int, int]] = {}
    txt = _leer_txt(proc_root / "stat")
    for line in txt.splitlines():
        if not line.startswith("cpu"):
            break
        parts = line.split()
        nombre = parts[0]
        nums = [int(x) for x in parts[1:] if x.isdigit()]
        if len(nums) < 4:
            continue
        idle = nums[3] + (nums[4] if len(nums) > 4 else 0)
        total = sum(nums)
        tiempos[nombre] = (idle, total)
    return tiempos


def _calcular_cpu_pct(prev: dict[str, tuple[int, int]], cur: dict[str, tuple[int, int]]) -> tuple[float, list[dict]]:
    total_pct = 0.0
    nucleos: list[dict] = []
    for k, (ci, ct) in cur.items():
        if k not in prev:
            continue
        pi, pt = prev[k]
        dt = ct - pt
        di = ci - pi
        pct = round(max(0.0, min(100.0, (1.0 - (di / dt)) * 100.0)), 1) if dt > 0 else 0.0
        if k == "cpu":
            total_pct = pct
        else:
            nucleos.append({"id": k, "pct": pct})
    return total_pct, nucleos


def _leer_memoria(proc_root: Path = Path("/proc")) -> dict:
    vals: dict[str, int] = {}
    for line in _leer_txt(proc_root / "meminfo").splitlines():
        if ":" not in line:
            continue
        k, rest = line.split(":", 1)
        m = re.match(r"\s*(\d+)", rest)
        if m:
            vals[k.strip()] = int(m.group(1)) * 1024  # kB -> B
    total = vals.get("MemTotal", 0)
    avail = vals.get("MemAvailable", vals.get("MemFree", 0))
    usado = max(0, total - avail)
    cache = vals.get("Cached", 0) + vals.get("Buffers", 0) + vals.get("SReclaimable", 0)
    swap_total = vals.get("SwapTotal", 0)
    swap_free = vals.get("SwapFree", 0)
    swap_usado = max(0, swap_total - swap_free)
    return {
        "total": total,
        "usado": usado,
        "disponible": avail,
        "cache": cache,
        "pct": round((usado / total) * 100.0, 1) if total > 0 else 0.0,
        "swap_total": swap_total,
        "swap_usado": swap_usado,
        "swap_pct": round((swap_usado / swap_total) * 100.0, 1) if swap_total > 0 else 0.0,
    }


def _leer_temperaturas(sys_root: Path = Path("/sys")) -> list[dict]:
    hw_dir = sys_root / "class/hwmon"
    if not hw_dir.is_dir():
        return []
    sensores: list[dict] = []
    etiquetas_map = {"k10temp": "CPU", "coretemp": "CPU", "amdgpu": "GPU", "nvme": "NVMe", "acpitz": "Placa"}
    for h in sorted(hw_dir.iterdir()):
        name = _leer_txt(h / "name")
        if name not in etiquetas_map:
            continue
        t_in = h / "temp1_input"
        raw = _leer_txt(t_in)
        if not raw or not raw.lstrip("-").isdigit():
            continue
        c = round(int(raw) / 1000.0, 1)
        if -10 <= c <= 140:
            sensores.append({"id": name, "label": etiquetas_map[name], "temp_c": c})
    return sensores


def _leer_bateria(sys_root: Path = Path("/sys")) -> dict | None:
    ps_dir = sys_root / "class/power_supply"
    if not ps_dir.is_dir():
        return None
    for d in sorted(ps_dir.iterdir()):
        if not d.name.startswith("BAT"):
            continue
        cap_raw = _leer_txt(d / "capacity")
        status = _leer_txt(d / "status") or "Desconocido"
        p_raw = _leer_txt(d / "power_now")
        c_raw = _leer_txt(d / "current_now")
        v_raw = _leer_txt(d / "voltage_now")
        watts = None
        if p_raw.isdigit():
            watts = round(int(p_raw) / 1e6, 1)
        elif c_raw.isdigit() and v_raw.isdigit():
            watts = round((int(c_raw) * int(v_raw)) / 1e12, 1)
        return {
            "nombre": d.name,
            "pct": int(cap_raw) if cap_raw.isdigit() else 0,
            "estado": status,
            "watts": watts,
        }
    return None


def _leer_gpu(sys_root: Path = Path("/sys")) -> dict | None:
    drm = sys_root / "class/drm"
    if not drm.is_dir():
        return None
    for card in sorted(drm.glob("card[0-9]*")):
        dev = card / "device"
        busy = _leer_txt(dev / "gpu_busy_percent")
        vram_u = _leer_txt(dev / "mem_info_vram_used")
        vram_t = _leer_txt(dev / "mem_info_vram_total")
        if busy or (vram_u and vram_t):
            return {
                "card": card.name,
                "busy_pct": int(busy) if busy.isdigit() else None,
                "vram_usada": int(vram_u) if vram_u.isdigit() else 0,
                "vram_total": int(vram_t) if vram_t.isdigit() else 0,
            }
    return None


def _leer_perfil_energia() -> str:
    if shutil.which("powerprofilesctl"):
        rc, out, _ = _run(["powerprofilesctl", "get"], timeout=2.0)
        if rc == 0 and out.strip():
            return out.strip()
    return ""


def _leer_load_y_uptime(proc_root: Path = Path("/proc")) -> tuple[list[float], int]:
    load = [0.0, 0.0, 0.0]
    lt = _leer_txt(proc_root / "loadavg")
    if lt:
        parts = lt.split()[:3]
        try:
            load = [round(float(x), 2) for x in parts]
        except ValueError:
            pass
    up = 0
    ut = _leer_txt(proc_root / "uptime")
    if ut:
        try:
            up = int(float(ut.split()[0]))
        except (ValueError, IndexError):
            pass
    return load, up


def _construir_snapshot(prev_cpu: dict[str, tuple[int, int]], cur_cpu: dict[str, tuple[int, int]]) -> dict:
    cpu_pct, nucleos = _calcular_cpu_pct(prev_cpu, cur_cpu)
    load, uptime = _leer_load_y_uptime()
    return {
        "ok": True,
        "cpu": {"pct": cpu_pct, "nucleos": nucleos, "load": load},
        "memoria": _leer_memoria(),
        "temperaturas": _leer_temperaturas(),
        "bateria": _leer_bateria(),
        "gpu": _leer_gpu(),
        "uptime_seg": uptime,
        "perfil": _leer_perfil_energia(),
        "generado": int(time.time()),
    }


def cmd_watch() -> int:
    prev = _leer_cpu_tiempos()
    time.sleep(0.25)
    while not _CANCEL.is_set():
        cur = _leer_cpu_tiempos()
        _emit(_construir_snapshot(prev, cur))
        prev = cur
        for _ in range(15):
            if _CANCEL.is_set():
                return 0
            time.sleep(0.1)
    return 0


def cmd_snapshot() -> dict:
    prev = _leer_cpu_tiempos()
    time.sleep(0.2)
    cur = _leer_cpu_tiempos()
    return _construir_snapshot(prev, cur)


def cmd_set_perfil(perfil: str) -> dict:
    if perfil not in PERFILES_VALIDOS:
        return {"ok": False, "error": f"Perfil inválido: {perfil}"}
    if shutil.which("powerprofilesctl"):
        rc, out, err = _run(["powerprofilesctl", "set", perfil], timeout=4.0)
        if rc == 0:
            return {"ok": True, "perfil": perfil, "mensaje": f"Perfil cambiado a {perfil}."}
        return {"ok": False, "error": (err or out).strip() or "No se pudo cambiar el perfil."}
    if shutil.which("cpupower"):
        gov = "powersave" if perfil == "power-saver" else "performance" if perfil == "performance" else "schedutil"
        rc, out, err = _run(["pkexec", "cpupower", "frequency-set", "-g", gov], timeout=15.0)
        if rc in (126, 127):
            return {"ok": False, "cancelado": True, "error": "Autenticación cancelada."}
        if rc == 0:
            return {"ok": True, "perfil": perfil, "mensaje": f"Governor cambiado a {gov}."}
        return {"ok": False, "error": (err or out).strip()}
    return {"ok": False, "error": "Ni powerprofilesctl ni cpupower están instalados."}


def _ventanas_hyprland() -> dict[int, dict]:
    mapa: dict[int, dict] = {}
    if not shutil.which("hyprctl"):
        return mapa
    rc, out, _ = _run(["hyprctl", "-j", "clients"], timeout=2.0)
    if rc != 0 or not out.strip():
        return mapa
    try:
        for c in json.loads(out):
            pid = c.get("pid")
            if isinstance(pid, int) and pid > 0 and pid not in mapa:
                mapa[pid] = {
                    "address": str(c.get("address") or ""),
                    "title": str(c.get("title") or ""),
                    "class": str(c.get("class") or ""),
                }
    except json.JSONDecodeError:
        pass
    return mapa


def parsear_procesos_ps(
    raw_ps: str,
    uid_actual: int | None = None,
    ventanas: dict[int, dict] | None = None,
    orden: str = "cpu",
    solo_usuario: bool = False,
    filtro: str = "",
) -> list[dict]:
    mi_uid = os.getuid() if uid_actual is None else uid_actual
    wmap = ventanas or {}
    q = filtro.strip().lower()
    procs: list[dict] = []
    for line in raw_ps.splitlines():
        parts = line.strip().split(None, 7)
        if len(parts) < 7:
            continue
        try:
            pid = int(parts[0])
            uid = int(parts[1])
            pcpu = float(parts[2])
            pmem = float(parts[3])
            rss_kb = int(parts[4])
        except ValueError:
            continue
        stat_s = parts[5]
        comm = parts[6]
        args = parts[7] if len(parts) > 7 else comm
        if solo_usuario and uid != mi_uid:
            continue
        if q and q not in comm.lower() and q not in args.lower() and q not in str(pid):
            continue
        win = wmap.get(pid)
        protegido = (pid <= 1) or (uid != mi_uid) or (comm.lower() in PROCESOS_PROTEGIDOS)
        procs.append({
            "pid": pid,
            "uid": uid,
            "cpu_pct": round(pcpu, 1),
            "ram_pct": round(pmem, 1),
            "rss_bytes": rss_kb * 1024,
            "estado": stat_s,
            "pausado": "T" in stat_s,
            "comm": comm,
            "args": args,
            "protegido": protegido,
            "ventana": win,
        })
    if orden == "ram":
        procs.sort(key=lambda p: (-p["rss_bytes"], -p["cpu_pct"]))
    else:
        procs.sort(key=lambda p: (-p["cpu_pct"], -p["rss_bytes"]))
    return procs[:80]


def cmd_procesos(orden: str = "cpu", solo_usuario: bool = False, filtro: str = "") -> dict:
    rc, out, err = _run(["ps", "-eo", "pid,uid,pcpu,pmem,rss,stat,comm,args", "--no-headers"], timeout=4.0)
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or "No se pudo leer la lista de procesos."}
    procs = parsear_procesos_ps(out, ventanas=_ventanas_hyprland(), orden=orden, solo_usuario=solo_usuario, filtro=filtro)
    return {"ok": True, "procesos": procs, "total": len(procs)}


def accion_proceso(pid: int, accion: str, dry_run: bool = False, uid_actual: int | None = None) -> dict:
    if pid <= 1:
        return {"ok": False, "protegido": True, "error": "PID protegido o inválido."}
    mapa = {
        "pausar": signal.SIGSTOP,
        "reanudar": signal.SIGCONT,
        "terminar": signal.SIGTERM,
        "matar": signal.SIGKILL,
    }
    if accion not in mapa:
        return {"ok": False, "error": f"Acción inválida: {accion}"}
    mi_uid = os.getuid() if uid_actual is None else uid_actual
    uid = None
    for l in _leer_txt(Path(f"/proc/{pid}/status")).splitlines():
        if l.startswith("Uid:"):
            parts = l.split()
            if len(parts) > 1 and parts[1].isdigit():
                uid = int(parts[1])
            break
    comm = _leer_txt(Path(f"/proc/{pid}/comm"))
    if not comm:
        return {"ok": False, "error": f"El proceso {pid} ya no existe."}
    if uid is None or uid != mi_uid:
        return {"ok": False, "protegido": True, "error": f"Operación bloqueada: {pid} pertenece a otro usuario/root."}
    if comm.lower() in PROCESOS_PROTEGIDOS:
        return {"ok": False, "protegido": True, "error": f"Operación bloqueada: «{comm}» es crítico para el escritorio."}

    sig = mapa[accion]
    if dry_run:
        return {"ok": True, "dry_run": True, "pid": pid, "signal": sig.name, "mensaje": f"[Simulación] {sig.name} -> {comm} ({pid})"}
    try:
        os.kill(pid, sig)
    except PermissionError:
        return {"ok": False, "protegido": True, "error": "Permiso denegado."}
    except ProcessLookupError:
        return {"ok": True, "mensaje": f"El proceso {pid} ya había terminado."}
    return {"ok": True, "pid": pid, "signal": sig.name, "mensaje": f"{sig.name} enviado a {comm} (PID {pid})."}


def parsear_servicios(raw: str, ambito: str) -> list[dict]:
    items: list[dict] = []
    for line in raw.splitlines():
        parts = line.split(None, 4)
        if len(parts) < 4:
            continue
        unit, load, active, sub = parts[:4]
        desc = parts[4].strip() if len(parts) > 4 else ""
        if not unit.endswith(".service"):
            continue
        items.append({
            "unit": unit,
            "ambito": ambito,
            "load": load,
            "active": active,
            "sub": sub,
            "descripcion": desc,
            "failed": active == "failed" or sub == "failed",
        })
    items.sort(key=lambda s: (not s["failed"], s["active"] != "active", s["unit"].lower()))
    return items


def cmd_servicios() -> dict:
    _, out_u, _ = _run(["systemctl", "--user", "list-units", "--type=service", "--all", "--no-pager", "--plain", "--no-legend"], timeout=5.0)
    _, out_s, _ = _run(["systemctl", "list-units", "--type=service", "--all", "--no-pager", "--plain", "--no-legend"], timeout=5.0)
    user_s = parsear_servicios(out_u, "user")
    sys_s = parsear_servicios(out_s, "system")
    return {
        "ok": True,
        "user": user_s,
        "system": sys_s,
        "failed_user": sum(1 for s in user_s if s["failed"]),
        "failed_system": sum(1 for s in sys_s if s["failed"]),
    }


def cmd_servicio_log(ambito: str, unit: str) -> dict:
    if ambito not in ("user", "system") or not UNIT_RE.match(unit):
        return {"ok": False, "error": "Ámbito o unidad inválida."}
    cmd = ["journalctl", "--no-pager", "-n", "30", "-o", "short"]
    cmd.extend(["--user-unit", unit] if ambito == "user" else ["-u", unit])
    rc, out, err = _run(cmd, timeout=5.0)
    if rc != 0 and not out.strip():
        return {"ok": False, "error": (err or "No se pudo leer el log.").strip()}
    return {"ok": True, "unit": unit, "ambito": ambito, "lineas": out.strip().splitlines()[-30:]}


def cmd_servicio_accion(ambito: str, unit: str, accion: str, dry_run: bool = False) -> dict:
    if ambito not in ("user", "system") or not UNIT_RE.match(unit) or accion not in ("start", "stop", "restart"):
        return {"ok": False, "error": "Parámetros inválidos."}
    if ambito == "user":
        cmd = ["systemctl", "--user", accion, unit]
    else:
        if not shutil.which("pkexec"):
            return {"ok": False, "error": "pkexec no está instalado."}
        cmd = ["pkexec", "systemctl", accion, unit]
    if dry_run:
        return {"ok": True, "dry_run": True, "comando": " ".join(cmd), "mensaje": f"[Simulación] {' '.join(cmd)}"}
    rc, out, err = _run(cmd, timeout=30.0 if ambito == "system" else 10.0)
    if ambito == "system" and rc in (126, 127):
        return {"ok": False, "cancelado": True, "error": "Autenticación cancelada por el usuario."}
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or f"No se pudo ejecutar {accion} en {unit}."}
    return {"ok": True, "mensaje": f"Servicio {unit}: {accion} completado."}


def parsear_blame(raw: str, limite: int = 20) -> list[dict]:
    items: list[dict] = []
    for line in raw.splitlines():
        m = re.match(r"^\s*([\d.]+)(ms|min|s)\s+(\S+)", line)
        if not m:
            continue
        val = float(m.group(1))
        unit_t = m.group(2)
        ms = val if unit_t == "ms" else val * 1000.0 if unit_t == "s" else val * 60000.0
        items.append({"unit": m.group(3), "ms": round(ms, 1), "texto": f"{m.group(1)}{unit_t}"})
    items.sort(key=lambda x: -x["ms"])
    top = items[:limite]
    max_ms = top[0]["ms"] if top else 1.0
    for it in top:
        it["pct"] = round((it["ms"] / max_ms) * 100.0, 1) if max_ms > 0 else 0.0
    return top


def cmd_arranque() -> dict:
    _, t_out, _ = _run(["systemd-analyze", "time"], timeout=4.0)
    _, b_out, _ = _run(["systemd-analyze", "blame", "--no-pager"], timeout=5.0)
    _, e_out, _ = _run(["systemctl", "list-unit-files", "--state=enabled", "--type=service", "--no-pager", "--no-legend"], timeout=5.0)
    habilitados = [l.split()[0] for l in e_out.splitlines() if l.strip()]
    return {
        "ok": True,
        "resumen": " ".join(t_out.strip().splitlines()),
        "blame": parsear_blame(b_out, limite=18),
        "habilitados": habilitados,
    }


def _parse_flag(args: list[str], flag: str, default: str = "") -> str:
    for i, a in enumerate(args):
        if a == flag and i + 1 < len(args):
            return args[i + 1]
        if a.startswith(flag + "="):
            return a.split("=", 1)[1]
    return default


def main(argv: list[str]) -> int:
    _set_pdeathsig()
    _install_signal_handlers()
    if not argv:
        return _emit(cmd_snapshot(), 0)

    orden = argv[0]
    resto = argv[1:]
    dry_run = "--dry-run" in resto

    if orden == "watch":
        return cmd_watch()
    if orden == "snapshot":
        r = cmd_snapshot()
    elif orden == "set-perfil" and resto:
        r = cmd_set_perfil(resto[0])
    elif orden == "procesos":
        r = cmd_procesos(
            orden=_parse_flag(resto, "--orden", "cpu"),
            solo_usuario="--solo-usuario" in resto,
            filtro=_parse_flag(resto, "--filtro", ""),
        )
    elif orden == "accion-proceso" and len(resto) >= 2 and resto[0].isdigit():
        r = accion_proceso(int(resto[0]), resto[1], dry_run=dry_run)
    elif orden == "servicios":
        r = cmd_servicios()
    elif orden == "servicio-log" and len(resto) >= 2:
        r = cmd_servicio_log(resto[0], resto[1])
    elif orden == "servicio-accion" and len(resto) >= 3:
        r = cmd_servicio_accion(resto[0], resto[1], resto[2], dry_run=dry_run)
    elif orden == "arranque":
        r = cmd_arranque()
    else:
        print(__doc__, file=sys.stderr)
        return 2

    return _emit(r, 0 if r.get("ok", False) or r.get("cancelado") else 1)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
