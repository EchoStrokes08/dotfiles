#!/usr/bin/env python3
"""Backend modular de Red, Bluetooth y Puertos Locales para Estudio de Red (Red.qml).

Cero valores hardcodeados: detecta dinámicamente interfaces, SSID, IP, gateway,
radio Wi-Fi / modo avión, dispositivos Bluetooth, puertos TCP/UDP en escucha,
perfiles VPN (NetworkManager / WireGuard / Tailscale) y servidores DNS.

Comandos:
  resumen                                   JSON rápido: interfaz activa, IP, gateway, radio, VPN, BT
  watch-speed [iface]                       Stream JSON cada 1 s con rx/tx B/s (solo con panel abierto)
  wifi-scan                                 Escaneo bajo demanda vía nmcli, deduplicado por SSID
  wifi-toggle <on|off>                      Activa o desactiva la radio Wi-Fi
  avion-toggle <on|off>                     Activa o desactiva el modo avión (todas las radios)
  wifi-conectar <ssid> [password]           Conecta a una red Wi-Fi (conocida o con clave)
  wifi-desconectar <iface>                  Desconecta la interfaz indicada
  bluetooth-estado                          Lista dispositivos emparejados (batería/perfil si existen)
  bluetooth-scan [segundos]                 Escaneo bajo demanda acotado (defecto 5 s)
  bt-conectar <mac>                         Conecta a un dispositivo Bluetooth
  bt-desconectar <mac>                      Desconecta un dispositivo Bluetooth
  bt-confiar <mac> [on|off]                 Marca o desmarca confianza en un dispositivo Bluetooth
  puertos                                   Lista sockets TCP/UDP en escucha (ss -tulpnH)
  matar-puerto <pid> [--force] [--dry-run]  Termina proceso propio del usuario (nunca root/críticos)
  diagnostico                               VPN, DNS y pruebas rápidas de conectividad + resumen copiable
"""
from __future__ import annotations

import ctypes
import json
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

PR_SET_PDEATHSIG = 1
MAC_RE = re.compile(r"^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$")
IFACE_RE = re.compile(r"^[A-Za-z0-9_.:@-]{1,32}$")

PROCESOS_PROTEGIDOS = {
    "hyprland", "qs", "quickshell", "systemd", "systemd-logind",
    "systemd-journald", "systemd-networkd", "systemd-resolved",
    "dbus-daemon", "dbus-broker", "pipewire", "pipewire-pulse",
    "wireplumber", "sshd", "sddm", "login", "networkmanager",
    "wpa_supplicant", "bluetoothd", "polkitd", "earlyoom",
}

PUERTOS_HTTP_PROBABLES = {80, 443, 3000, 3001, 4173, 4200, 5000, 5173, 5174, 8000, 8080, 8081, 8443, 8888, 9000}
PROCS_HTTP_PROBABLES = ("node", "vite", "next", "python", "uvicorn", "gunicorn", "flask", "django", "caddy", "nginx", "httpd", "bun", "deno", "ruby", "php")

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


def _run(
    cmd: list[str],
    timeout: float = 8.0,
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


def _split_nmcli_escaped(line: str) -> list[str]:
    """Divide una línea de nmcli -t respetando ':' escapados como '\\:'."""
    out: list[str] = []
    cur: list[str] = []
    esc = False
    for ch in line:
        if esc:
            cur.append(ch)
            esc = False
        elif ch == "\\":
            esc = True
        elif ch == ":":
            out.append("".join(cur))
            cur = []
        else:
            cur.append(ch)
    out.append("".join(cur))
    return out


def _banda_desde_freq(freq_str: str) -> str:
    m = re.search(r"(\d+)", freq_str or "")
    if not m:
        return ""
    mhz = int(m.group(1))
    if mhz >= 5900:
        return "6 GHz"
    if mhz >= 4900:
        return "5 GHz"
    if mhz >= 2400:
        return "2.4 GHz"
    return f"{mhz} MHz"


def parsear_wifi_nmcli(raw_list: str, conocidas: set[str] | None = None) -> list[dict]:
    """Parsea salida de `nmcli -t -f IN-USE,SSID,BSSID,SIGNAL,FREQ,SECURITY device wifi list`."""
    conocidas_set = conocidas or set()
    por_ssid: dict[str, dict] = {}
    for line in raw_list.splitlines():
        if not line.strip():
            continue
        cols = _split_nmcli_escaped(line)
        if len(cols) < 6:
            continue
        in_use, ssid, bssid, signal_s, freq, security = cols[:6]
        ssid = ssid.strip()
        if not ssid:
            continue
        try:
            sig = max(0, min(100, int(signal_s.strip())))
        except ValueError:
            sig = 0
        item = {
            "ssid": ssid,
            "bssid": bssid.strip(),
            "en_uso": in_use.strip() == "*",
            "senal": sig,
            "frecuencia": freq.strip(),
            "banda": _banda_desde_freq(freq),
            "seguridad": security.strip() or "Abierta",
            "abierta": not security.strip() or security.strip() == "--",
            "conocida": ssid in conocidas_set,
        }
        prev = por_ssid.get(ssid)
        if prev is None or (item["en_uso"] and not prev["en_uso"]) or (not prev["en_uso"] and item["senal"] > prev["senal"]):
            por_ssid[ssid] = item
    return sorted(por_ssid.values(), key=lambda x: (not x["en_uso"], not x["conocida"], -x["senal"], x["ssid"].lower()))


def _conexiones_conocidas() -> set[str]:
    rc, out, _ = _run(["nmcli", "-t", "-f", "NAME,TYPE", "connection", "show"], timeout=3.0)
    if rc != 0:
        return set()
    nombres: set[str] = set()
    for line in out.splitlines():
        cols = _split_nmcli_escaped(line)
        if len(cols) >= 2 and "wireless" in cols[1]:
            nombres.add(cols[0].strip())
    return nombres


def _interfaz_activa_y_gateway() -> tuple[str, str, str, str]:
    """Devuelve (iface, tipo, ip_local, gateway)."""
    iface = ""
    gateway = ""
    ip_local = ""
    tipo = ""

    rc_r, out_r, _ = _run(["ip", "-j", "route", "show", "default"], timeout=2.0)
    if rc_r == 0 and out_r.strip():
        try:
            routes = json.loads(out_r)
            if routes:
                iface = str(routes[0].get("dev") or "")
                gateway = str(routes[0].get("gateway") or "")
                ip_local = str(routes[0].get("prefsrc") or "")
        except (json.JSONDecodeError, ValueError):
            pass

    if not iface:
        rc_d, out_d, _ = _run(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE", "device"], timeout=2.0)
        if rc_d == 0:
            for l in out_d.splitlines():
                cols = _split_nmcli_escaped(l)
                if len(cols) >= 3 and cols[2] == "connected" and cols[1] in ("wifi", "ethernet"):
                    iface, tipo = cols[0], cols[1]
                    break

    if iface and not tipo:
        if Path(f"/sys/class/net/{iface}/wireless").exists():
            tipo = "wifi"
        elif iface.startswith(("en", "eth")):
            tipo = "ethernet"
        else:
            tipo = "otro"

    if iface and not ip_local:
        rc_a, out_a, _ = _run(["ip", "-j", "addr", "show", "dev", iface], timeout=2.0)
        if rc_a == 0 and out_a.strip():
            try:
                objs = json.loads(out_a)
                for obj in objs:
                    for ai in obj.get("addr_info") or []:
                        if ai.get("family") == "inet" and ai.get("local"):
                            ip_local = str(ai["local"])
                            break
            except (json.JSONDecodeError, ValueError):
                pass
    return iface, tipo, ip_local, gateway


def _ssid_activo(iface: str) -> str:
    if not iface:
        return ""
    rc, out, _ = _run(["nmcli", "-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device"], timeout=2.0)
    if rc != 0:
        return ""
    for l in out.splitlines():
        cols = _split_nmcli_escaped(l)
        if len(cols) >= 4 and cols[0] == iface and cols[2] == "connected":
            return cols[3]
    return ""


def _estado_radios() -> tuple[bool, bool]:
    """Devuelve (wifi_activo, modo_avion)."""
    wifi_on = False
    avion = False
    rc, out, _ = _run(["nmcli", "-t", "-f", "WIFI,WWAN", "radio"], timeout=2.0)
    if rc == 0 and out.strip():
        cols = out.strip().splitlines()[0].split(":")
        wifi_on = cols[0].strip().lower() == "enabled"
        wwan_on = len(cols) > 1 and cols[1].strip().lower() == "enabled"
        avion = (not wifi_on) and (not wwan_on)
    if shutil.which("rfkill"):
        rc_k, out_k, _ = _run(["rfkill", "-J"], timeout=2.0)
        if rc_k == 0 and out_k.strip():
            try:
                devs = json.loads(out_k).get("rfkilldevices") or []
                if devs and all(d.get("soft") == "blocked" for d in devs):
                    avion = True
            except json.JSONDecodeError:
                pass
    return wifi_on, avion


def _vpn_estado() -> dict:
    perfiles: list[dict] = []
    activos: list[str] = []
    rc, out, _ = _run(["nmcli", "-t", "-f", "NAME,TYPE,DEVICE", "connection", "show"], timeout=3.0)
    if rc == 0:
        for l in out.splitlines():
            cols = _split_nmcli_escaped(l)
            if len(cols) >= 3 and cols[1] in ("vpn", "wireguard"):
                activo = bool(cols[2].strip()) and cols[2].strip() != "--"
                perfiles.append({"nombre": cols[0], "tipo": cols[1], "activo": activo, "interfaz": cols[2] if activo else ""})
                if activo:
                    activos.append(cols[0])

    ts_info = None
    if shutil.which("tailscale"):
        rc_t, out_t, _ = _run(["tailscale", "status", "--json"], timeout=2.0)
        if rc_t == 0 and out_t.strip():
            try:
                d = json.loads(out_t)
                backend = str(d.get("BackendState") or "")
                ips = d.get("TailscaleIPs") or []
                ts_info = {
                    "estado": backend,
                    "activo": backend == "Running",
                    "ips": ips,
                }
                if backend == "Running":
                    activos.append("Tailscale")
            except json.JSONDecodeError:
                pass

    return {"activa": len(activos) > 0, "activos": activos, "perfiles": perfiles, "tailscale": ts_info}


def _bluetooth_activo() -> tuple[bool, str]:
    if not shutil.which("bluetoothctl"):
        return False, ""
    rc, out, _ = _run(["bluetoothctl", "show"], timeout=2.0)
    if rc != 0:
        return False, ""
    powered = "Powered: yes" in out
    m = re.search(r"Name:\s*(.+)", out)
    return powered, (m.group(1).strip() if m else "Adaptador Bluetooth")


def cmd_resumen() -> dict:
    iface, tipo, ip_local, gateway = _interfaz_activa_y_gateway()
    ssid = _ssid_activo(iface) if tipo == "wifi" else ""
    wifi_on, avion = _estado_radios()
    vpn = _vpn_estado()
    bt_on, bt_name = _bluetooth_activo()
    return {
        "ok": True,
        "interfaz": iface,
        "tipo": tipo,
        "conectado": bool(iface and ip_local),
        "ssid": ssid,
        "conexion": _ssid_activo(iface),
        "ip_local": ip_local,
        "gateway": gateway,
        "wifi_activo": wifi_on,
        "modo_avion": avion,
        "vpn": vpn,
        "bluetooth": {"activo": bt_on, "nombre": bt_name},
        "herramientas": {
            k: bool(shutil.which(k))
            for k in ("nmcli", "bluetoothctl", "ss", "ping", "resolvectl", "tailscale", "wg", "wl-copy")
        },
        "generado": int(time.time()),
    }


def _leer_bytes_net(iface: str) -> tuple[int, int] | None:
    base = Path(f"/sys/class/net/{iface}/statistics")
    try:
        rx = int((base / "rx_bytes").read_text().strip())
        tx = int((base / "tx_bytes").read_text().strip())
        return rx, tx
    except (OSError, ValueError):
        return None


def cmd_watch_speed(iface_arg: str = "") -> int:
    iface = iface_arg.strip()
    if not iface:
        iface, _, _, _ = _interfaz_activa_y_gateway()
    if not iface or not IFACE_RE.match(iface):
        _emit({"ok": False, "rx_bps": 0, "tx_bps": 0, "iface": ""})
        return 0
    prev = _leer_bytes_net(iface)
    prev_t = time.monotonic()
    while not _CANCEL.is_set():
        time.sleep(1.0)
        if _CANCEL.is_set():
            break
        cur = _leer_bytes_net(iface)
        cur_t = time.monotonic()
        if prev is not None and cur is not None:
            dt = max(0.1, cur_t - prev_t)
            rx_bps = max(0.0, (cur[0] - prev[0]) / dt)
            tx_bps = max(0.0, (cur[1] - prev[1]) / dt)
            _emit({"ok": True, "iface": iface, "rx_bps": round(rx_bps), "tx_bps": round(tx_bps)})
        prev, prev_t = cur, cur_t
    return 0


def cmd_wifi_scan() -> dict:
    if not shutil.which("nmcli"):
        return {"ok": False, "error": "nmcli no está instalado."}
    rc, out, err = _run(
        ["nmcli", "-t", "-f", "IN-USE,SSID,BSSID,SIGNAL,FREQ,SECURITY", "device", "wifi", "list", "--rescan", "yes"],
        timeout=12.0,
    )
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or "No se pudieron escanear las redes Wi-Fi."}
    conocidas = _conexiones_conocidas()
    redes = parsear_wifi_nmcli(out, conocidas=conocidas)
    return {"ok": True, "redes": redes, "total": len(redes)}


def cmd_wifi_toggle(estado: str) -> dict:
    if estado not in ("on", "off"):
        return {"ok": False, "error": "Uso: wifi-toggle <on|off>"}
    rc, out, err = _run(["nmcli", "radio", "wifi", estado], timeout=5.0)
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or "No se pudo cambiar el estado del Wi-Fi."}
    return {"ok": True, "wifi_activo": estado == "on", "mensaje": "Wi-Fi activado." if estado == "on" else "Wi-Fi desactivado."}


def cmd_avion_toggle(estado: str) -> dict:
    if estado not in ("on", "off"):
        return {"ok": False, "error": "Uso: avion-toggle <on|off>"}
    # Modo avión ON = radio all off
    objetivo = "off" if estado == "on" else "on"
    rc, out, err = _run(["nmcli", "radio", "all", objetivo], timeout=5.0)
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or "No se pudo cambiar el modo avión."}
    return {"ok": True, "modo_avion": estado == "on", "mensaje": "Modo avión activado." if estado == "on" else "Modo avión desactivado."}


def cmd_wifi_conectar(ssid: str, password: str = "") -> dict:
    ssid = ssid.strip()
    if not ssid:
        return {"ok": False, "error": "SSID vacío."}
    conocidas = _conexiones_conocidas()
    if ssid in conocidas and not password:
        cmd = ["nmcli", "connection", "up", "id", ssid]
    elif password:
        cmd = ["nmcli", "device", "wifi", "connect", ssid, "password", password]
    else:
        cmd = ["nmcli", "device", "wifi", "connect", ssid]
    rc, out, err = _run(cmd, timeout=20.0)
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or f"No se pudo conectar a «{ssid}»."}
    return {"ok": True, "mensaje": f"Conectado a «{ssid}»."}


def cmd_wifi_desconectar(iface: str) -> dict:
    if not IFACE_RE.match(iface):
        return {"ok": False, "error": "Interfaz inválida."}
    rc, out, err = _run(["nmcli", "device", "disconnect", iface], timeout=8.0)
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or f"No se pudo desconectar {iface}."}
    return {"ok": True, "mensaje": f"Interfaz {iface} desconectada."}


def parsear_bt_devices(raw: str) -> list[dict]:
    dispositivos: list[dict] = []
    vistos: set[str] = set()
    for line in raw.splitlines():
        m = re.match(r"^\s*Device\s+([0-9A-Fa-f:]{17})\s+(.*)$", line)
        if not m:
            continue
        mac = m.group(1).upper()
        if mac in vistos:
            continue
        vistos.add(mac)
        dispositivos.append({"mac": mac, "nombre": m.group(2).strip() or mac})
    return dispositivos


def _bt_info(mac: str) -> dict:
    rc, out, _ = _run(["bluetoothctl", "info", mac], timeout=2.5)
    if rc != 0:
        return {}
    conectado = "Connected: yes" in out
    emparejado = "Paired: yes" in out
    confiable = "Trusted: yes" in out
    m_bat = re.search(r"Battery Percentage:.*\((\d+)\)", out)
    bateria = int(m_bat.group(1)) if m_bat else -1
    m_icon = re.search(r"Icon:\s*(\S+)", out)
    icono = m_icon.group(1).lower() if m_icon else ""
    es_audio = any(k in out.lower() for k in ("audio sink", "audio source", "headset", "handsfree", "a2dp")) or ("audio" in icono)
    return {
        "conectado": conectado,
        "emparejado": emparejado,
        "confiable": confiable,
        "bateria": bateria,
        "icono": icono,
        "es_audio": es_audio,
    }


def cmd_bluetooth_estado() -> dict:
    if not shutil.which("bluetoothctl"):
        return {"ok": False, "error": "bluetoothctl no está instalado."}
    powered, adapter = _bluetooth_activo()
    rc, out, _ = _run(["bluetoothctl", "devices", "Paired"], timeout=3.0)
    if rc != 0:
        rc, out, _ = _run(["bluetoothctl", "devices"], timeout=3.0)
    devs = []
    for d in parsear_bt_devices(out):
        info = _bt_info(d["mac"])
        devs.append({**d, **info})
    devs.sort(key=lambda x: (not x.get("conectado"), x["nombre"].lower()))
    return {"ok": True, "activo": powered, "adaptador": adapter, "dispositivos": devs}


def cmd_bluetooth_scan(segundos: int = 5) -> dict:
    if not shutil.which("bluetoothctl"):
        return {"ok": False, "error": "bluetoothctl no está instalado."}
    segs = max(2, min(10, int(segundos)))
    _run(["bluetoothctl", "--timeout", str(segs), "scan", "on"], timeout=segs + 3.0)
    rc, out, _ = _run(["bluetoothctl", "devices"], timeout=3.0)
    devs = []
    for d in parsear_bt_devices(out):
        info = _bt_info(d["mac"])
        devs.append({**d, **info})
    devs.sort(key=lambda x: (not x.get("conectado"), not x.get("emparejado"), x["nombre"].lower()))
    return {"ok": True, "dispositivos": devs, "escaneado": True}


def _validar_mac(mac: str) -> str | None:
    m = mac.strip().upper()
    return m if MAC_RE.match(m) else None


def cmd_bt_accion(accion: str, mac: str, extra: str = "on") -> dict:
    m = _validar_mac(mac)
    if not m:
        return {"ok": False, "error": "Dirección MAC inválida."}
    if accion == "conectar":
        cmd = ["bluetoothctl", "connect", m]
        ok_msg = f"Conectado a {m}."
    elif accion == "desconectar":
        cmd = ["bluetoothctl", "disconnect", m]
        ok_msg = f"Desconectado {m}."
    elif accion == "confiar":
        sub = "trust" if extra != "off" else "untrust"
        cmd = ["bluetoothctl", sub, m]
        ok_msg = f"Dispositivo {m} {'marcado como confiable' if sub == 'trust' else 'ya no es confiable'}."
    else:
        return {"ok": False, "error": f"Acción Bluetooth desconocida: {accion}"}
    rc, out, err = _run(cmd, timeout=12.0)
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or f"No se pudo completar {accion}."}
    return {"ok": True, "mensaje": ok_msg}


def _uid_y_cmd_de_pid(pid: int) -> tuple[int | None, str]:
    uid = None
    cmdline = ""
    try:
        for l in Path(f"/proc/{pid}/status").read_text(encoding="utf-8", errors="ignore").splitlines():
            if l.startswith("Uid:"):
                uid = int(l.split()[1])
                break
    except (OSError, ValueError, IndexError):
        pass
    try:
        raw = Path(f"/proc/{pid}/cmdline").read_bytes()
        cmdline = raw.replace(b"\x00", b" ").decode("utf-8", errors="ignore").strip()
    except OSError:
        pass
    return uid, cmdline


def parsear_puertos_ss(raw_ss: str, uid_actual: int | None = None, resolver_proc: bool = True) -> list[dict]:
    """Parsea salida de `ss -tulpnH`."""
    mi_uid = os.getuid() if uid_actual is None else uid_actual
    resultados: list[dict] = []
    vistos: set[tuple[str, str, int, int]] = set()
    for line in raw_ss.splitlines():
        cols = line.split()
        if len(cols) < 5:
            continue
        proto = cols[0].lower()
        local = cols[4]
        if ":" not in local:
            continue
        host, port_s = local.rsplit(":", 1)
        host = host.strip("[]")
        if not port_s.isdigit():
            continue
        puerto = int(port_s)
        proc_col = " ".join(cols[6:]) if len(cols) > 6 else ""
        m = re.search(r'"([^"]+)",pid=(\d+)', proc_col)
        proceso = m.group(1) if m else ""
        pid = int(m.group(2)) if m else 0
        key = (proto, host, puerto, pid)
        if key in vistos:
            continue
        vistos.add(key)

        uid = None
        cmdline = ""
        if pid > 0 and resolver_proc:
            uid, cmdline = _uid_y_cmd_de_pid(pid)

        es_protegido = (pid <= 1) or (proceso.lower() in PROCESOS_PROTEGIDOS)
        puede_terminar = (pid > 1) and (uid == mi_uid) and (not es_protegido)
        es_http = proto.startswith("tcp") and (
            puerto in PUERTOS_HTTP_PROBABLES or any(p in proceso.lower() for p in PROCS_HTTP_PROBABLES)
        )
        url_host = "127.0.0.1" if host in ("0.0.0.0", "*", "::", "") else (f"[{host}]" if ":" in host else host)
        resultados.append({
            "proto": proto,
            "host": host,
            "puerto": puerto,
            "proceso": proceso or "Sistema",
            "pid": pid,
            "uid": uid,
            "cmdline": cmdline,
            "es_http": es_http,
            "url": f"http://{url_host}:{puerto}" if es_http else "",
            "protegido": es_protegido,
            "puede_terminar": puede_terminar,
        })
    resultados.sort(key=lambda x: (not x["puede_terminar"], x["puerto"], x["proto"]))
    return resultados


def cmd_puertos() -> dict:
    if not shutil.which("ss"):
        return {"ok": False, "error": "ss (iproute2) no está instalado."}
    rc, out, err = _run(["ss", "-tulpnH"], timeout=4.0)
    if rc != 0:
        return {"ok": False, "error": (err or out).strip() or "No se pudieron listar los puertos."}
    puertos = parsear_puertos_ss(out)
    return {"ok": True, "puertos": puertos, "total": len(puertos)}


def matar_proceso_puerto(pid: int, force: bool = False, dry_run: bool = False, uid_actual: int | None = None) -> dict:
    """Termina únicamente procesos propios del usuario que no sean críticos."""
    if pid <= 1:
        return {"ok": False, "protegido": True, "error": "PID inválido o protegido."}
    mi_uid = os.getuid() if uid_actual is None else uid_actual
    uid, cmdline = _uid_y_cmd_de_pid(pid)
    comm = ""
    try:
        comm = Path(f"/proc/{pid}/comm").read_text(encoding="utf-8", errors="ignore").strip()
    except OSError:
        return {"ok": False, "error": f"El proceso {pid} ya no existe."}
    if uid is None or uid != mi_uid:
        return {"ok": False, "protegido": True, "error": f"Operación bloqueada: el proceso {pid} pertenece a otro usuario/root."}
    if comm.lower() in PROCESOS_PROTEGIDOS:
        return {"ok": False, "protegido": True, "error": f"Operación bloqueada: «{comm}» es un proceso crítico del escritorio."}

    sig = signal.SIGKILL if force else signal.SIGTERM
    sig_name = "SIGKILL" if force else "SIGTERM"
    if dry_run:
        return {"ok": True, "dry_run": True, "pid": pid, "signal": sig_name, "mensaje": f"[Simulación] Se enviaría {sig_name} a {comm} (PID {pid})."}
    try:
        os.kill(pid, sig)
    except PermissionError:
        return {"ok": False, "protegido": True, "error": "Permiso denegado para terminar este proceso."}
    except ProcessLookupError:
        return {"ok": True, "mensaje": f"El proceso {pid} ya había terminado."}
    return {"ok": True, "pid": pid, "signal": sig_name, "mensaje": f"{sig_name} enviado a {comm} (PID {pid}).", "cmdline": cmdline}


def _leer_dns() -> list[str]:
    servidores: list[str] = []
    if shutil.which("resolvectl"):
        rc, out, _ = _run(["resolvectl", "dns"], timeout=2.5)
        if rc == 0:
            for m in re.finditer(r"(\d+\.\d+\.\d+\.\d+(?:#\S+)?|[0-9a-fA-F:]+::[0-9a-fA-F:]*(?:#\S+)?)", out):
                s = m.group(1)
                if s not in servidores:
                    servidores.append(s)
    if not servidores:
        try:
            for l in Path("/etc/resolv.conf").read_text(encoding="utf-8", errors="ignore").splitlines():
                if l.startswith("nameserver"):
                    ip = l.split()[1].strip()
                    if ip not in servidores:
                        servidores.append(ip)
        except (OSError, IndexError):
            pass
    return servidores[:8]


def _ping_host(host: str) -> dict:
    if not host or not shutil.which("ping"):
        return {"host": host, "ok": False, "ms": None}
    rc, out, _ = _run(["ping", "-c", "1", "-W", "2", host], timeout=3.0)
    ms = None
    m = re.search(r"time=([\d.]+)\s*ms", out)
    if m:
        ms = round(float(m.group(1)), 1)
    return {"host": host, "ok": rc == 0, "ms": ms}


def cmd_diagnostico() -> dict:
    iface, tipo, ip_local, gateway = _interfaz_activa_y_gateway()
    vpn = _vpn_estado()
    dns = _leer_dns()

    pruebas = []
    if gateway:
        pruebas.append({"nombre": "Gateway local", **_ping_host(gateway)})
    pruebas.append({"nombre": "Internet (IP 1.1.1.1)", **_ping_host("1.1.1.1")})

    t0 = time.monotonic()
    try:
        socket.getaddrinfo("archlinux.org", 443, type=socket.SOCK_STREAM)
        dns_ok = True
        dns_ms = round((time.monotonic() - t0) * 1000, 1)
    except OSError:
        dns_ok = False
        dns_ms = None
    pruebas.append({"nombre": "Resolución DNS", "host": "archlinux.org", "ok": dns_ok, "ms": dns_ms})

    resumen_texto = "\n".join([
        f"Interfaz: {iface or 'ninguna'} ({tipo or '-'}) · IP: {ip_local or '-'} · GW: {gateway or '-'}",
        f"VPN: {', '.join(vpn['activos']) if vpn['activa'] else 'inactiva'}",
        f"DNS: {', '.join(dns) if dns else '-'}",
        *[f"Test {p['nombre']} ({p['host']}): {'OK' if p['ok'] else 'FALLO'}" + (f" ({p['ms']} ms)" if p['ms'] is not None else "") for p in pruebas],
    ])
    return {
        "ok": True,
        "vpn": vpn,
        "dns": dns,
        "pruebas": pruebas,
        "resumen_texto": resumen_texto,
    }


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
    elif orden == "watch-speed":
        return cmd_watch_speed(resto[0] if resto else "")
    elif orden == "wifi-scan":
        r = cmd_wifi_scan()
    elif orden == "wifi-toggle" and resto:
        r = cmd_wifi_toggle(resto[0])
    elif orden == "avion-toggle" and resto:
        r = cmd_avion_toggle(resto[0])
    elif orden == "wifi-conectar" and resto:
        r = cmd_wifi_conectar(resto[0], resto[1] if len(resto) > 1 else "")
    elif orden == "wifi-desconectar" and resto:
        r = cmd_wifi_desconectar(resto[0])
    elif orden == "bluetooth-estado":
        r = cmd_bluetooth_estado()
    elif orden == "bluetooth-scan":
        r = cmd_bluetooth_scan(int(resto[0]) if resto and resto[0].isdigit() else 5)
    elif orden == "bt-conectar" and resto:
        r = cmd_bt_accion("conectar", resto[0])
    elif orden == "bt-desconectar" and resto:
        r = cmd_bt_accion("desconectar", resto[0])
    elif orden == "bt-confiar" and resto:
        r = cmd_bt_accion("confiar", resto[0], resto[1] if len(resto) > 1 else "on")
    elif orden == "puertos":
        r = cmd_puertos()
    elif orden == "matar-puerto" and resto and resto[0].isdigit():
        r = matar_proceso_puerto(int(resto[0]), force="--force" in resto, dry_run=dry_run)
    elif orden == "diagnostico":
        r = cmd_diagnostico()
    else:
        print(__doc__, file=sys.stderr)
        return 2

    return _emit(r, 0 if r.get("ok", False) else 1)


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
