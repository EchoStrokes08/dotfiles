#!/usr/bin/env python3
"""Backend modular de PipeWire / PulseAudio / EasyEffects / BlueZ para Estudio de Audio (Sonido.qml).

Sin IDs ni direcciones MAC fijas: detecta dinámicamente salidas, entradas, apps,
baterías Bluetooth (UPower / BlueZ), perfiles/códecs, EasyEffects y rutas de PipeWire.

Comandos:
  estado                                  JSON completo del estado actual
  watch                                   Stream JSON reactivo vía pactl subscribe
  meters <sink_monitor> [source_name]     Stream JSON de niveles VU (~18 fps, solo mientras el panel está abierto)
  set-default-sink <sink>                 Cambia salida predeterminada y realinea EasyEffects y apps
  set-default-source <source>             Cambia micrófono predeterminado y mueve grabaciones activas
  set-sink-vol <sink> <pct> [balance]     Ajusta volumen (0..150%) preservando o aplicando balance (-1..1)
  set-sink-balance <sink> <balance>       Ajusta balance estéreo (-1.0..1.0)
  toggle-sink-mute <sink>                 Silencia / reactiva salida
  set-sink-port <sink> <port>             Cambia puerto físico de salida
  set-source-vol <source> <pct>           Ajusta ganancia de entrada (0..150%)
  toggle-source-mute <source>             Silencia / reactiva entrada
  set-source-port <source> <port>         Cambia puerto físico de entrada
  set-card-profile <card> <profile>       Cambia perfil/códec de tarjeta (ej. A2DP LDAC/AAC/SBC/HFP)
  set-app-vol <out|in> <idx> <pct>        Ajusta volumen por aplicación (0..150%)
  toggle-app-mute <out|in> <idx>          Silencia / reactiva una aplicación
  move-app <out|in> <idx> <target>        Redirige una aplicación a otra salida/entrada
  move-all-apps <target_sink>             Mueve todas las apps de reproducción a una salida
  easyeffects <Portatil|Voz|off|bypass-toggle>
  sync-routes                             Repara y alinea salida predeterminada, EasyEffects y apps
  test-tone <sink> <left|right|both>      Reproduce un tono limpio de prueba directo a la salida
"""
from __future__ import annotations

import array
import ctypes
import json
import math
import os
import re
import select
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
import wave
from pathlib import Path

PR_SET_PDEATHSIG = 1
SONIDO_SH = Path.home() / ".config/hypr/scripts/sonido.sh"
ESTADO_SONIDO = Path.home() / ".local/state/sonido"
RUTAS_STATE = Path.home() / ".local/state/orion-audio-rutas.json"
PRESETS_DIR = Path.home() / ".local/share/easyeffects/output"
RUNTIME_PRESET_NAME = "_orion_rutas"

PERFIL_CODEC_MAP = {
    "a2dp-sink": "LDAC",
    "a2dp-sink-aac": "AAC",
    "a2dp-sink-sbc_xq": "SBC-XQ",
    "a2dp-sink-sbc": "SBC",
    "a2dp-sink-aptx": "aptX",
    "a2dp-sink-aptx_hd": "aptX HD",
    "a2dp-sink-aptx_ll": "aptX LL",
    "a2dp-sink-ldac": "LDAC",
    "headset-head-unit": "Manos libres",
    "headset-head-unit-cvsd": "Manos libres (CVSD)",
    "headset-head-unit-msbc": "Manos libres (mSBC)",
}

RATE_METER = 8000
CHUNK_FRAMES = 400  # 50ms
CHUNK_BYTES = CHUNK_FRAMES * 2


def _set_pdeathsig() -> None:
    """Garantiza que watch/meters terminen si el proceso padre (Quickshell) muere."""
    try:
        libc = ctypes.CDLL("libc.so.6", use_errno=True)
        libc.prctl(PR_SET_PDEATHSIG, signal.SIGTERM, 0, 0, 0)
    except OSError:
        pass


def _run(cmd: list[str], timeout: float = 4.0) -> tuple[int, str, str]:
    try:
        r = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            timeout=timeout,
            check=False,
        )
        return r.returncode, r.stdout, r.stderr
    except (OSError, subprocess.TimeoutExpired) as exc:
        return 1, "", str(exc)


def _pactl_json(*args: str, fallback=None):
    rc, out, _ = _run(["pactl", "--format=json", *args], timeout=3.0)
    if rc != 0 or not out.strip():
        return [] if fallback is None else fallback
    try:
        return json.loads(out)
    except json.JSONDecodeError:
        return [] if fallback is None else fallback


def _es_sink_virtual(sink: dict) -> bool:
    name = sink.get("name") or ""
    props = sink.get("properties") or {}
    return (
        name == "easyeffects_sink"
        or name.startswith("easyeffects_")
        or str(props.get("node.virtual", "")).lower() == "true"
        or props.get("factory.name") == "support.null-audio-sink"
    )


def _es_source_virtual(source: dict) -> bool:
    name = source.get("name") or ""
    props = source.get("properties") or {}
    return (
        props.get("device.class") == "monitor"
        or name.endswith(".monitor")
        or name.startswith("easyeffects_")
        or str(props.get("node.virtual", "")).lower() == "true"
    )


def _es_stream_interno(stream: dict) -> bool:
    props = stream.get("properties") or {}
    app_name = (props.get("application.name") or "").lower()
    app_id = (props.get("application.id") or "").lower()
    node_name = (props.get("node.name") or "").lower()
    return (
        app_name == "orion-audio-meter"
        or app_id == "com.github.wwmm.easyeffects"
        or node_name.startswith("ee_")
        or node_name.startswith("bluez_capture_internal")
        or node_name.startswith("cava")
        or app_name == "cava"
    )


def _parse_pct(value_obj) -> int:
    if isinstance(value_obj, dict):
        s = str(value_obj.get("value_percent", "0%")).strip().rstrip("%")
        try:
            return int(round(float(s)))
        except ValueError:
            pass
        raw = value_obj.get("value")
        if isinstance(raw, (int, float)):
            return int(round(raw / 655.36))
    return 0


def _extraer_vol_y_balance(node: dict) -> tuple[int, float, bool]:
    vol_map = node.get("volume") or {}
    fl = vol_map.get("front-left")
    fr = vol_map.get("front-right")
    if fl is not None and fr is not None:
        lv = _parse_pct(fl)
        rv = _parse_pct(fr)
        base = max(lv, rv)
        if base <= 0:
            bal = float(node.get("balance", 0.0) or 0.0)
        elif lv == rv:
            bal = 0.0
        else:
            bal = (rv - lv) / base
        bal = max(-1.0, min(1.0, round(bal, 2)))
        return max(0, min(150, base)), bal, True
    if vol_map:
        first = next(iter(vol_map.values()))
        return max(0, min(150, _parse_pct(first))), 0.0, False
    return 0, 0.0, False


def calcular_canales_volumen(pct: int, balance: float) -> tuple[int, int]:
    """Calcula porcentajes (L, R) en 0..150 a partir del volumen base y balance -1..1."""
    base = max(0, min(150, int(round(pct))))
    bal = max(-1.0, min(1.0, float(balance)))
    if bal > 0:
        left = int(round(base * (1.0 - bal)))
        right = base
    elif bal < 0:
        left = base
        right = int(round(base * (1.0 + bal)))
    else:
        left = base
        right = base
    return max(0, min(150, left)), max(0, min(150, right))


def _clasificar_dispositivo(node: dict, es_entrada: bool = False) -> str:
    props = node.get("properties") or {}
    bus = (props.get("device.bus") or "").lower()
    name = (node.get("name") or "").lower()
    desc = (node.get("description") or "").lower()
    port = (node.get("active_port") or "").lower()

    if bus == "bluetooth" or name.startswith("bluez_"):
        return "bluetooth"
    if "hdmi" in port or "hdmi" in name or "displayport" in desc:
        return "hdmi"
    if bus == "usb" or "usb" in name:
        return "usb"
    if es_entrada:
        return "mic"
    if "headphone" in port or "headset" in port or "auricular" in desc:
        return "headphones"
    if "speaker" in port or "altavoz" in desc or "analog" in name:
        return "speaker"
    return "other"


def _limpiar_nombre_salida(node: dict) -> str:
    props = node.get("properties") or {}
    desc = (node.get("description") or props.get("device.description") or node.get("name") or "").strip()
    desc = re.sub(r"\s+(Estéreo analógico|Analog Stereo|Digital Stereo.*)$", "", desc, flags=re.IGNORECASE)
    return desc.strip() or (node.get("name") or "Dispositivo")


def _formatear_puertos(node: dict) -> list[dict]:
    active = node.get("active_port")
    puertos = []
    for p in node.get("ports") or []:
        avail = str(p.get("availability", "unknown")).lower()
        puertos.append({
            "name": p.get("name", ""),
            "description": p.get("description") or p.get("name", ""),
            "available": avail != "not available",
            "availability": avail,
            "active": p.get("name") == active,
        })
    return puertos


def _normalizar_mac(texto: str) -> str | None:
    m = re.search(r"([0-9A-Fa-f]{2}[:_]){5}[0-9A-Fa-f]{2}", texto or "")
    if not m:
        return None
    return m.group(0).replace("_", ":").upper()


def _leer_baterias_bluetooth(macs_objetivo: set[str] | None = None) -> dict[str, int]:
    """Obtiene porcentajes de batería Bluetooth desde UPower y fallback bluetoothctl."""
    baterias: dict[str, int] = {}
    rc, out, _ = _run(["upower", "-e"], timeout=2.5)
    if rc == 0:
        for line in out.splitlines():
            path = line.strip()
            if "dev_" not in path.lower():
                continue
            rc_i, info, _ = _run(["upower", "-i", path], timeout=2.0)
            if rc_i != 0:
                continue
            mac = _normalizar_mac(path)
            if not mac:
                m_np = re.search(r"native-path:\s*(\S+)", info)
                if m_np:
                    mac = _normalizar_mac(m_np.group(1))
            m_pct = re.search(r"percentage:\s*(\d+)\s*%", info)
            if mac and m_pct:
                baterias[mac] = max(0, min(100, int(m_pct.group(1))))

    if macs_objetivo:
        for mac in macs_objetivo:
            mac_u = mac.upper()
            if mac_u in baterias:
                continue
            rc_b, info_b, _ = _run(["bluetoothctl", "info", mac_u], timeout=2.0)
            if rc_b == 0:
                m_bt = re.search(r"Battery Percentage:.*\((\d+)\)", info_b)
                if m_bt:
                    baterias[mac_u] = max(0, min(100, int(m_bt.group(1))))
    return baterias


def _etiqueta_perfil_bt(nombre: str, descripcion: str) -> str:
    m = re.search(r"codec\s+([A-Za-z0-9_-]+)", descripcion or "", re.IGNORECASE)
    if nombre.startswith("headset-head-unit"):
        if m:
            return f"Manos libres ({m.group(1).upper()})"
        return PERFIL_CODEC_MAP.get(nombre, "Manos libres")
    if nombre in PERFIL_CODEC_MAP:
        return PERFIL_CODEC_MAP[nombre]
    if m:
        return m.group(1).upper()
    return descripcion or nombre


def _info_bluetooth_de_card(card: dict, sink_props: dict, baterias: dict[str, int]) -> dict | None:
    cprops = card.get("properties") or {}
    if cprops.get("device.bus") != "bluetooth" and not (card.get("name") or "").startswith("bluez_card."):
        return None
    mac = (
        cprops.get("api.bluez5.address")
        or sink_props.get("api.bluez5.address")
        or _normalizar_mac(card.get("name") or "")
        or ""
    ).upper()
    active_profile = card.get("active_profile") or ""
    perfiles = []
    for pname, pdata in (card.get("profiles") or {}).items():
        if pname == "off":
            continue
        desc = (pdata or {}).get("description", pname)
        perfiles.append({
            "name": pname,
            "label": _etiqueta_perfil_bt(pname, desc),
            "description": desc,
            "available": bool((pdata or {}).get("available", True)),
            "active": pname == active_profile,
            "is_hfp": pname.startswith("headset-head-unit"),
            "priority": int((pdata or {}).get("priority", 0) or 0),
        })
    perfiles.sort(key=lambda p: (1 if p["is_hfp"] else 0, -p["priority"], p["label"]))

    codec_raw = (sink_props.get("api.bluez5.codec") or "").strip().upper()
    if not codec_raw:
        active_obj = next((p for p in perfiles if p["active"]), None)
        codec_raw = active_obj["label"] if active_obj else active_profile

    return {
        "mac": mac,
        "battery": baterias.get(mac, -1),
        "codec": codec_raw.replace("_", "-"),
        "active_profile": active_profile,
        "profiles": perfiles,
        "is_hfp": active_profile.startswith("headset-head-unit"),
    }


def _parse_pw_links(raw: str) -> list[tuple[str, str]]:
    """Parsea la salida de `pw-link -l` en pares (origen, destino) sin duplicados."""
    links: list[tuple[str, str]] = []
    seen: set[tuple[str, str]] = set()
    current: str | None = None
    for line in raw.splitlines():
        if not line.strip():
            continue
        if not line.startswith((" ", "\t")):
            current = line.strip()
        elif current:
            s = line.strip()
            if s.startswith("|->"):
                dst = s[3:].strip()
                pair = (current, dst)
                if pair not in seen:
                    seen.add(pair)
                    links.append(pair)
            elif s.startswith("|<-"):
                src = s[3:].strip()
                pair = (src, current)
                if pair not in seen:
                    seen.add(pair)
                    links.append(pair)
    return links


def _node_base(port_full: str) -> str:
    return port_full.split(":", 1)[0] if ":" in port_full else port_full


def _ee_destinos(links: list[tuple[str, str]], sinks_fisicos: set[str]) -> list[str]:
    destinos: set[str] = set()
    for src, dst in links:
        if _node_base(src) == "ee_soe_output_level":
            dnode = _node_base(dst)
            if dnode in sinks_fisicos:
                destinos.add(dnode)
    return sorted(destinos)


def _leer_perfil_guardado() -> str:
    try:
        val = ESTADO_SONIDO.read_text(encoding="utf-8").strip()
        return val if val in ("Portatil", "Voz", "off") else "Portatil"
    except OSError:
        return "Portatil"


def _listar_presets_ee() -> list[str]:
    presets = []
    if PRESETS_DIR.is_dir():
        for p in sorted(PRESETS_DIR.glob("*.json")):
            if p.stem == RUNTIME_PRESET_NAME:
                continue
            presets.append(p.stem)
    return presets or ["Portatil", "Voz"]


def _cargar_rutas_state() -> dict:
    try:
        data = json.loads(RUTAS_STATE.read_text(encoding="utf-8"))
        if isinstance(data, dict):
            excl = [str(x) for x in data.get("excluidas_ee", []) if x]
            rutas = {str(k): str(v) for k, v in (data.get("rutas_app") or {}).items() if k and v}
            return {"excluidas_ee": sorted(set(excl)), "rutas_app": rutas}
    except (OSError, json.JSONDecodeError):
        pass
    return {"excluidas_ee": [], "rutas_app": {}}


def _guardar_rutas_state(state: dict) -> None:
    RUTAS_STATE.parent.mkdir(parents=True, exist_ok=True)
    limpio = {
        "excluidas_ee": sorted({str(x) for x in state.get("excluidas_ee", []) if x}),
        "rutas_app": {str(k): str(v) for k, v in (state.get("rutas_app") or {}).items() if k and v},
    }
    RUTAS_STATE.write_text(json.dumps(limpio, ensure_ascii=False, indent=2), encoding="utf-8")


def _aplicar_perfil_ee(base_profile: str | None = None, excluidas: list[str] | None = None) -> tuple[bool, str]:
    """Aplica el perfil EasyEffects combinando la blocklist dinámica sin tocar los JSON base."""
    perfil = base_profile if base_profile in ("Portatil", "Voz") else _leer_perfil_guardado()
    if perfil not in ("Portatil", "Voz"):
        perfil = "Portatil"
    if excluidas is None:
        excluidas = _cargar_rutas_state()["excluidas_ee"]
    excluidas = sorted({str(x) for x in excluidas if x})

    runtime_path = PRESETS_DIR / f"{RUNTIME_PRESET_NAME}.json"
    if not excluidas:
        if runtime_path.exists():
            try:
                runtime_path.unlink()
            except OSError:
                pass
        rc, _, err = _run(["easyeffects", "-l", perfil], timeout=4.0)
        return rc == 0, err.strip()

    base_path = PRESETS_DIR / f"{perfil}.json"
    if not base_path.is_file():
        return False, f"No existe el perfil base {perfil}"
    try:
        data = json.loads(base_path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        return False, str(exc)

    out_cfg = data.setdefault("output", {})
    base_bl = [str(x) for x in (out_cfg.get("blocklist") or []) if x]
    merged = list(dict.fromkeys(base_bl + excluidas))
    out_cfg["blocklist"] = merged

    try:
        PRESETS_DIR.mkdir(parents=True, exist_ok=True)
        runtime_path.write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding="utf-8")
    except OSError as exc:
        return False, str(exc)

    rc, _, err = _run(["easyeffects", "-l", RUNTIME_PRESET_NAME], timeout=4.0)
    return rc == 0, err.strip()


def _limpiar_metadata_nodo(node_id) -> None:
    if not node_id:
        return
    nid = str(node_id)
    for key in ("target.node", "target.object"):
        _run(["pw-metadata", "-n", "default", "-d", nid, key], timeout=1.5)


def _sink_actual_de_stream(idx: str) -> str:
    sinks = _pactl_json("list", "sinks", fallback=[])
    sink_by_idx = {s.get("index"): s.get("name", "") for s in sinks}
    for si in _pactl_json("list", "sink-inputs", fallback=[]):
        if str(si.get("index")) == str(idx):
            return sink_by_idx.get(si.get("sink"), "")
    return ""


def _ee_bypass_activo() -> bool | None:
    rc, out, _ = _run(["easyeffects", "-b", "3"], timeout=2.0)
    if rc != 0:
        return None
    val = out.strip()
    if val == "1":
        return True
    if val == "2":
        return False
    return None


def _construir_rutas(
    links: list[tuple[str, str]],
    sinks_fisicos: dict[str, dict],
    sources_fisicos: dict[str, dict],
    default_sink: str,
    ee_running: bool,
    ee_targets: list[str],
    apps_salida: list[dict],
    apps_entrada: list[dict],
    rutas_app: dict[str, str] | None = None,
) -> tuple[list[dict], int]:
    """Resume las rutas activas de PipeWire ocultando saltos internos de EasyEffects."""
    rutas: list[dict] = []
    seen: set[tuple[str, str, str]] = set()
    desalineadas = 0
    rutas_app = rutas_app or {}

    def add_ruta(origen: str, destino: str, tipo: str, detalle: str = "") -> None:
        key = (origen, destino, tipo)
        if key in seen:
            return
        seen.add(key)
        rutas.append({"origen": origen, "destino": destino, "tipo": tipo, "detalle": detalle})

    # Salidas de aplicaciones
    for app in apps_salida:
        sname = app["sink_name"]
        if sname == "easyeffects_sink":
            add_ruta(app["name"], "EasyEffects", "app", "Con efectos")
        elif sname in sinks_fisicos:
            label = sinks_fisicos[sname]["short_name"]
            if rutas_app.get(app["name"]) == sname:
                add_ruta(app["name"], label, "app", "Ruta fija")
            elif default_sink and sname != default_sink:
                add_ruta(app["name"], label, "desalineado", "Distinta a la salida activa")
                desalineadas += 1
            else:
                add_ruta(app["name"], label, "app", "Directa")
        else:
            add_ruta(app["name"], sname or "Sin destino", "desalineado", "Destino desconocido")
            desalineadas += 1

    # Enlace EasyEffects -> salida física
    if ee_running:
        for tgt in ee_targets:
            label = sinks_fisicos[tgt]["short_name"] if tgt in sinks_fisicos else tgt
            if default_sink and tgt != default_sink:
                add_ruta("EasyEffects", label, "desalineado", "No coincide con la salida activa")
                desalineadas += 1
            else:
                add_ruta("EasyEffects", label, "efectos", "Salida procesada")
        if apps_salida and any(a["sink_name"] == "easyeffects_sink" for a in apps_salida) and not ee_targets:
            add_ruta("EasyEffects", "Sin enlace físico", "desalineado", "Requiere sincronización")
            desalineadas += 1

    # Entradas de aplicaciones (micrófonos)
    for app in apps_entrada:
        src_name = app["source_name"]
        if src_name == "easyeffects_source":
            add_ruta("EasyEffects Mic", app["name"], "entrada", "Con efectos")
        elif src_name in sources_fisicos:
            add_ruta(sources_fisicos[src_name]["short_name"], app["name"], "entrada", "Directa")
        else:
            # Añadir si hay enlaces reales desde una fuente física
            add_ruta(src_name or "Entrada", app["name"], "entrada", "")

    # Comprobar cualquier enlace directo extraño en pw-link hacia sinks no predeterminados
    for src, dst in links:
        snode = _node_base(src)
        dnode = _node_base(dst)
        if snode == "orion-audio-meter" or dnode == "orion-audio-meter":
            continue
        if snode.startswith("ee_") and dnode.startswith("ee_"):
            continue
        if dnode in sinks_fisicos and snode == "ee_soe_output_level":
            continue
        if snode.startswith("ee_") or dnode == "easyeffects_sink" or dnode.startswith("ee_"):
            continue
        # Ignorar enlaces de apps ya mostrados
        if any(a["name"].lower() == snode.lower() for a in apps_salida):
            continue

    return rutas, desalineadas


def build_state(
    info: dict | None = None,
    sinks: list[dict] | None = None,
    sources: list[dict] | None = None,
    sink_inputs: list[dict] | None = None,
    source_outputs: list[dict] | None = None,
    cards: list[dict] | None = None,
    pw_links_raw: str | None = None,
    baterias: dict[str, int] | None = None,
    ee_bypass_override: bool | None = None,
    ee_running_override: bool | None = None,
    rutas_state_override: dict | None = None,
) -> dict:
    """Construye el estado JSON limpio de PipeWire. Acepta datos inyectados para pruebas."""
    info = info if info is not None else _pactl_json("info", fallback={})
    sinks = sinks if sinks is not None else _pactl_json("list", "sinks", fallback=[])
    sources = sources if sources is not None else _pactl_json("list", "sources", fallback=[])
    sink_inputs = sink_inputs if sink_inputs is not None else _pactl_json("list", "sink-inputs", fallback=[])
    source_outputs = source_outputs if source_outputs is not None else _pactl_json("list", "source-outputs", fallback=[])
    cards = cards if cards is not None else _pactl_json("list", "cards", fallback=[])
    if pw_links_raw is None:
        _, pw_links_raw, _ = _run(["pw-link", "-l"], timeout=2.5)

    cards_by_name = {c.get("name", ""): c for c in cards}
    links = _parse_pw_links(pw_links_raw or "")

    sinks_fisicos_raw = [s for s in sinks if not _es_sink_virtual(s)]
    sinks_fisicos_names = {s.get("name", "") for s in sinks_fisicos_raw}
    sources_fisicos_raw = [s for s in sources if not _es_source_virtual(s)]

    # Detectar EasyEffects
    ee_sink_present = any((s.get("name") or "") == "easyeffects_sink" for s in sinks)
    if ee_running_override is not None:
        ee_running = ee_running_override
    else:
        ee_running = ee_sink_present or (_run(["pgrep", "-x", "easyeffects"], timeout=1.0)[0] == 0)
    ee_targets = _ee_destinos(links, sinks_fisicos_names) if ee_running else []
    ee_routed_to = ee_targets[0] if ee_targets else ""
    ee_profile = _leer_perfil_guardado()
    ee_bypass = ee_bypass_override if ee_bypass_override is not None else (_ee_bypass_activo() if ee_running else None)

    # Detectar default físico
    raw_default_sink = info.get("default_sink_name") or ""
    raw_default_source = info.get("default_source_name") or ""
    default_sink_es_virtual = raw_default_sink == "easyeffects_sink" or (
        bool(raw_default_sink) and raw_default_sink not in sinks_fisicos_names
    )
    default_sink = ee_routed_to if (raw_default_sink == "easyeffects_sink" and ee_routed_to) else raw_default_sink
    if default_sink not in sinks_fisicos_names and sinks_fisicos_raw:
        default_sink = sinks_fisicos_raw[0].get("name", "")

    # Baterías Bluetooth dinámicas (solo si hay tarjetas BT)
    bt_macs = set()
    for c in cards:
        cprops = c.get("properties") or {}
        if cprops.get("device.bus") == "bluetooth" or (c.get("name") or "").startswith("bluez_card."):
            mac = cprops.get("api.bluez5.address") or _normalizar_mac(c.get("name") or "")
            if mac:
                bt_macs.add(mac.upper())
    if baterias is None:
        baterias = _leer_baterias_bluetooth(bt_macs) if bt_macs else {}

    # Formatear salidas físicas
    salidas = []
    salidas_map: dict[str, dict] = {}
    for s in sinks_fisicos_raw:
        name = s.get("name", "")
        props = s.get("properties") or {}
        card_name = props.get("device.name") or ""
        card = cards_by_name.get(card_name, {})
        vol, bal, can_bal = _extraer_vol_y_balance(s)
        short = _limpiar_nombre_salida(s)
        bt_info = _info_bluetooth_de_card(card, props, baterias) if card else None
        item = {
            "index": s.get("index", -1),
            "name": name,
            "description": s.get("description") or short,
            "short_name": short,
            "state": s.get("state", "SUSPENDED"),
            "kind": _clasificar_dispositivo(s, es_entrada=False),
            "volume": vol,
            "balance": bal,
            "can_balance": can_bal,
            "mute": bool(s.get("mute", False)),
            "is_default": name == default_sink,
            "via_easyeffects": bool(ee_running and name in ee_targets),
            "sample_spec": s.get("sample_specification") or "",
            "monitor": f"{name}.monitor",
            "card_name": card_name,
            "ports": _formatear_puertos(s),
            "active_port": s.get("active_port") or "",
            "bluetooth": bt_info,
        }
        salidas.append(item)
        salidas_map[name] = item

    # Orden: predeterminada primero, luego RUNNING/IDLE, luego nombre
    salidas.sort(key=lambda x: (0 if x["is_default"] else 1, 0 if x["state"] == "RUNNING" else 1, x["short_name"].lower()))

    # Formatear entradas físicas (micrófonos)
    entradas = []
    entradas_map: dict[str, dict] = {}
    for s in sources_fisicos_raw:
        name = s.get("name", "")
        props = s.get("properties") or {}
        card_name = props.get("device.name") or ""
        vol, _, _ = _extraer_vol_y_balance(s)
        short = _limpiar_nombre_salida(s)
        item = {
            "index": s.get("index", -1),
            "name": name,
            "description": s.get("description") or short,
            "short_name": short,
            "state": s.get("state", "SUSPENDED"),
            "kind": _clasificar_dispositivo(s, es_entrada=True),
            "volume": vol,
            "mute": bool(s.get("mute", False)),
            "is_default": name == raw_default_source,
            "sample_spec": s.get("sample_specification") or "",
            "card_name": card_name,
            "ports": _formatear_puertos(s),
            "active_port": s.get("active_port") or "",
        }
        entradas.append(item)
        entradas_map[name] = item
    entradas.sort(key=lambda x: (0 if x["is_default"] else 1, 0 if x["state"] == "RUNNING" else 1, x["short_name"].lower()))

    sink_by_idx = {s.get("index"): s.get("name", "") for s in sinks}
    source_by_idx = {s.get("index"): s.get("name", "") for s in sources}

    # Apps de reproducción
    rutas_state = rutas_state_override if rutas_state_override is not None else _cargar_rutas_state()
    rutas_app = rutas_state.get("rutas_app") or {}
    apps_salida = []
    for si in sink_inputs:
        if _es_stream_interno(si):
            continue
        props = si.get("properties") or {}
        vol, _, _ = _extraer_vol_y_balance(si)
        sname = sink_by_idx.get(si.get("sink"), "")
        eff = ee_routed_to if (sname == "easyeffects_sink" and ee_routed_to) else sname
        app_name = props.get("application.name") or props.get("node.name") or props.get("media.name") or "Aplicación"
        fijada = bool(rutas_app.get(app_name) and rutas_app.get(app_name) == eff)
        apps_salida.append({
            "index": si.get("index", -1),
            "name": app_name,
            "media_name": props.get("media.name") or "",
            "sink_index": si.get("sink", -1),
            "sink_name": sname,
            "effective_sink": eff,
            "via_easyeffects": sname == "easyeffects_sink",
            "fijada": fijada,
            "volume": vol,
            "mute": bool(si.get("mute", False)),
            "corked": bool(si.get("corked", False)),
        })

    # Apps usando micrófono
    apps_entrada = []
    for so in source_outputs:
        if _es_stream_interno(so):
            continue
        props = so.get("properties") or {}
        vol, _, _ = _extraer_vol_y_balance(so)
        src_name = source_by_idx.get(so.get("source"), "")
        app_name = props.get("application.name") or props.get("node.name") or props.get("media.name") or "Aplicación"
        apps_entrada.append({
            "index": so.get("index", -1),
            "name": app_name,
            "media_name": props.get("media.name") or "",
            "source_index": so.get("source", -1),
            "source_name": src_name,
            "volume": vol,
            "mute": bool(so.get("mute", False)),
            "corked": bool(so.get("corked", False)),
        })

    rutas, desalineadas = _construir_rutas(
        links, salidas_map, entradas_map, default_sink, ee_running, ee_targets, apps_salida, apps_entrada, rutas_app
    )
    if default_sink_es_virtual:
        desalineadas += 1

    ee_misrouted = bool(ee_running and ee_routed_to and default_sink and ee_routed_to != default_sink)

    return {
        "server": info.get("server_name") or "PipeWire",
        "default_sink": default_sink,
        "default_sink_virtual": default_sink_es_virtual,
        "default_source": raw_default_source,
        "salidas": salidas,
        "entradas": entradas,
        "apps_salida": apps_salida,
        "apps_entrada": apps_entrada,
        "easyeffects": {
            "running": ee_running,
            "profile": ee_profile,
            "presets": _listar_presets_ee(),
            "bypass": ee_bypass,
            "routed_to": ee_routed_to,
            "routed_name": salidas_map[ee_routed_to]["short_name"] if ee_routed_to in salidas_map else "",
            "misrouted": ee_misrouted,
        },
        "rutas": rutas,
        "desalineadas": desalineadas,
        "ok": True,
    }


def _alinear_easyeffects(target_sink: str) -> int:
    """Fuerza que ee_soe_output_level enlace únicamente con target_sink."""
    _, raw, _ = _run(["pw-link", "-l"], timeout=2.0)
    links = _parse_pw_links(raw)
    sinks_all = _pactl_json("list", "sinks", fallback=[])
    sinks_fisicos = {s.get("name", "") for s in sinks_all if not _es_sink_virtual(s)}
    if target_sink not in sinks_fisicos:
        return 0

    reparados = 0
    tiene_ee_out = any(_node_base(src) == "ee_soe_output_level" for src, _ in links)
    if not tiene_ee_out:
        return 0

    for src, dst in links:
        if _node_base(src) == "ee_soe_output_level" and _node_base(dst) in sinks_fisicos:
            if _node_base(dst) != target_sink:
                rc, _, _ = _run(["pw-link", "-d", src, dst], timeout=2.0)
                if rc == 0:
                    reparados += 1

    # Re-verificar enlaces hacia target_sink
    _, raw2, _ = _run(["pw-link", "-l"], timeout=2.0)
    links2 = _parse_pw_links(raw2)
    for ch in ("FL", "FR"):
        src_p = f"ee_soe_output_level:output_{ch}"
        dst_p = f"{target_sink}:playback_{ch}"
        if (src_p, dst_p) not in links2:
            rc, _, _ = _run(["pw-link", src_p, dst_p], timeout=2.0)
            if rc == 0:
                reparados += 1
    return reparados


def cmd_set_default_sink(target: str) -> dict:
    sinks = _pactl_json("list", "sinks", fallback=[])
    sink_obj = next((s for s in sinks if s.get("name") == target), None)
    if not sink_obj:
        return {"ok": False, "mensaje": "Salida no encontrada"}
    if _es_sink_virtual(sink_obj):
        return {"ok": False, "mensaje": "No se puede fijar un sink virtual como salida predeterminada"}

    rc, _, err = _run(["pactl", "set-default-sink", target], timeout=3.0)
    if rc != 0:
        return {"ok": False, "mensaje": err.strip() or "Error al cambiar salida"}

    time.sleep(0.18)
    _alinear_easyeffects(target)

    # Mover apps que hayan quedado en otro sink físico
    sink_by_idx = {s.get("index"): s.get("name", "") for s in sinks}
    movidas = 0
    for si in _pactl_json("list", "sink-inputs", fallback=[]):
        if _es_stream_interno(si):
            continue
        cur = sink_by_idx.get(si.get("sink"), "")
        if cur and cur != target and cur != "easyeffects_sink":
            rc_m, _, _ = _run(["pactl", "move-sink-input", str(si["index"]), target], timeout=2.0)
            if rc_m == 0:
                movidas += 1

    short = _limpiar_nombre_salida(sink_obj)
    msg = f"Salida activa: {short}" + (f" ({movidas} app(s) movida(s))" if movidas else "")
    return {"ok": True, "mensaje": msg}


def cmd_set_default_source(target: str) -> dict:
    sources = _pactl_json("list", "sources", fallback=[])
    src_obj = next((s for s in sources if s.get("name") == target), None)
    if not src_obj:
        return {"ok": False, "mensaje": "Entrada no encontrada"}
    rc, _, err = _run(["pactl", "set-default-source", target], timeout=3.0)
    if rc != 0:
        return {"ok": False, "mensaje": err.strip() or "Error al cambiar micrófono"}
    source_by_idx = {s.get("index"): s.get("name", "") for s in sources}
    for so in _pactl_json("list", "source-outputs", fallback=[]):
        if _es_stream_interno(so):
            continue
        cur = source_by_idx.get(so.get("source"), "")
        if cur and cur != target and cur != "easyeffects_source":
            _run(["pactl", "move-source-output", str(so["index"]), target], timeout=2.0)
    return {"ok": True, "mensaje": f"Micrófono activo: {_limpiar_nombre_salida(src_obj)}"}


def cmd_set_sink_vol(sink: str, pct_str: str, balance_str: str | None = None) -> dict:
    pct = max(0, min(150, int(round(float(pct_str)))))
    sinks = _pactl_json("list", "sinks", fallback=[])
    obj = next((s for s in sinks if s.get("name") == sink), None)
    if not obj:
        return {"ok": False, "mensaje": "Salida no encontrada"}
    _, cur_bal, can_bal = _extraer_vol_y_balance(obj)
    bal = cur_bal if balance_str is None else max(-1.0, min(1.0, float(balance_str)))
    if can_bal:
        lv, rv = calcular_canales_volumen(pct, bal)
        rc, _, err = _run(["pactl", "set-sink-volume", sink, f"{lv}%", f"{rv}%"], timeout=2.0)
    else:
        rc, _, err = _run(["pactl", "set-sink-volume", sink, f"{pct}%"], timeout=2.0)
    return {"ok": rc == 0, "mensaje": "" if rc == 0 else (err.strip() or "Error al ajustar volumen")}


def cmd_set_sink_balance(sink: str, balance_str: str) -> dict:
    bal = max(-1.0, min(1.0, float(balance_str)))
    sinks = _pactl_json("list", "sinks", fallback=[])
    obj = next((s for s in sinks if s.get("name") == sink), None)
    if not obj:
        return {"ok": False, "mensaje": "Salida no encontrada"}
    base_vol, _, can_bal = _extraer_vol_y_balance(obj)
    if not can_bal:
        return {"ok": False, "mensaje": "Este dispositivo no admite balance estéreo"}
    lv, rv = calcular_canales_volumen(base_vol, bal)
    rc, _, err = _run(["pactl", "set-sink-volume", sink, f"{lv}%", f"{rv}%"], timeout=2.0)
    return {"ok": rc == 0, "mensaje": "" if rc == 0 else (err.strip() or "Error al ajustar balance")}


def cmd_set_card_profile(card: str, profile: str) -> dict:
    rc, _, err = _run(["pactl", "set-card-profile", card, profile], timeout=5.0)
    if rc != 0:
        return {"ok": False, "mensaje": err.strip() or "No se pudo cambiar el perfil"}
    time.sleep(0.4)
    # Si la tarjeta BT ahora tiene un sink disponible y EasyEffects estaba activo, realinear si es la salida por defecto
    info = _pactl_json("info", fallback={})
    def_sink = info.get("default_sink_name") or ""
    if def_sink and def_sink != "easyeffects_sink":
        _alinear_easyeffects(def_sink)
    return {"ok": True, "mensaje": f"Perfil aplicado: {_etiqueta_perfil_bt(profile, profile)}"}


def cmd_easyeffects(action: str) -> dict:
    if action in ("Portatil", "Voz", "off"):
        if not SONIDO_SH.is_file():
            return {"ok": False, "mensaje": "No se encontró sonido.sh"}
        rc, _, err = _run([str(SONIDO_SH), action], timeout=10.0)
        if rc != 0:
            return {"ok": False, "mensaje": err.strip() or "No se pudo aplicar el perfil"}
        time.sleep(0.25)
        info = _pactl_json("info", fallback={})
        def_sink = info.get("default_sink_name") or ""
        if def_sink and def_sink != "easyeffects_sink":
            _alinear_easyeffects(def_sink)
        labels = {"Portatil": "Perfil Música aplicado", "Voz": "Perfil Voz aplicado", "off": "EasyEffects detenido"}
        return {"ok": True, "mensaje": labels[action]}
    if action == "bypass-toggle":
        cur = _ee_bypass_activo()
        if cur is None:
            return {"ok": False, "mensaje": "EasyEffects no está ejecutándose"}
        nuevo = "2" if cur else "1"
        rc, _, err = _run(["easyeffects", "-b", nuevo], timeout=3.0)
        if rc != 0:
            return {"ok": False, "mensaje": err.strip() or "No se pudo cambiar el bypass"}
        return {"ok": True, "mensaje": "Efectos reactivados" if cur else "EasyEffects en bypass"}
    return {"ok": False, "mensaje": "Acción de EasyEffects inválida"}


def cmd_move_app(kind: str, idx: str, target: str) -> dict:
    if kind == "in":
        rc, _, err = _run(["pactl", "move-source-output", idx, target], timeout=2.5)
        return {"ok": rc == 0, "mensaje": "Entrada redirigida" if rc == 0 else (err.strip() or "No se pudo mover la entrada")}

    info = _pactl_json("info", fallback={})
    sinks = _pactl_json("list", "sinks", fallback=[])
    target_obj = next((s for s in sinks if s.get("name") == target), None)
    if not target_obj:
        return {"ok": False, "mensaje": "Salida destino no encontrada"}
    if _es_sink_virtual(target_obj):
        return {"ok": False, "mensaje": "Selecciona una salida física"}

    sinks_fisicos = {s.get("name", "") for s in sinks if not _es_sink_virtual(s)}
    sink_inputs = _pactl_json("list", "sink-inputs", fallback=[])
    si = next((x for x in sink_inputs if str(x.get("index")) == str(idx)), None)
    if not si:
        return {"ok": False, "mensaje": "La aplicación ya no está reproduciendo audio"}

    props = si.get("properties") or {}
    app_name = props.get("application.name") or props.get("node.name") or props.get("media.name") or ""
    node_name = props.get("node.name") or ""
    object_id = props.get("object.id")
    app_keys = list(dict.fromkeys([k for k in (app_name, node_name) if k]))

    ee_sink_present = any((s.get("name") or "") == "easyeffects_sink" for s in sinks)
    _, pw_raw, _ = _run(["pw-link", "-l"], timeout=2.0)
    ee_dest = _ee_destinos(_parse_pw_links(pw_raw), sinks_fisicos) if ee_sink_present else []
    ee_routed_to = ee_dest[0] if ee_dest else ""
    def_sink = info.get("default_sink_name") or ""

    state = _cargar_rutas_state()
    excluidas = set(state["excluidas_ee"])
    rutas_app = dict(state["rutas_app"])
    short_target = _limpiar_nombre_salida(target_obj)

    if ee_sink_present and target != ee_routed_to:
        # Excluir la app de EasyEffects para que no vuelva a capturarla
        for k in app_keys:
            excluidas.add(k)
        if app_name:
            rutas_app[app_name] = target
        _guardar_rutas_state({"excluidas_ee": list(excluidas), "rutas_app": rutas_app})

        ok_ee, err_ee = _aplicar_perfil_ee(excluidas=list(excluidas))
        if not ok_ee:
            return {"ok": False, "mensaje": err_ee or "No se pudo actualizar la exclusión en EasyEffects"}
        time.sleep(0.15)
        _limpiar_metadata_nodo(object_id)
        rc, _, err = _run(["pactl", "move-sink-input", str(idx), target], timeout=2.5)
        if rc != 0:
            return {"ok": False, "mensaje": err.strip() or "No se pudo redirigir la app"}
        time.sleep(0.18)
        actual = _sink_actual_de_stream(str(idx))
        if actual != target:
            _limpiar_metadata_nodo(object_id)
            _run(["pactl", "move-sink-input", str(idx), target], timeout=2.5)
            time.sleep(0.22)
            actual = _sink_actual_de_stream(str(idx))
        if actual and actual != target:
            return {"ok": False, "mensaje": f"EasyEffects retuvo la app en {actual}"}
        return {"ok": True, "mensaje": f"{app_name or 'App'} → {short_target} (fija)"}

    if ee_sink_present and target == ee_routed_to:
        for k in app_keys:
            excluidas.discard(k)
        if app_name:
            rutas_app.pop(app_name, None)
        _guardar_rutas_state({"excluidas_ee": list(excluidas), "rutas_app": rutas_app})
        _aplicar_perfil_ee(excluidas=list(excluidas))
        _limpiar_metadata_nodo(object_id)
        rc, _, err = _run(["pactl", "move-sink-input", str(idx), "easyeffects_sink"], timeout=2.5)
        if rc != 0:
            rc, _, err = _run(["pactl", "move-sink-input", str(idx), target], timeout=2.5)
        return {"ok": rc == 0, "mensaje": f"{app_name or 'App'} → {short_target}" if rc == 0 else (err.strip() or "No se pudo mover la app")}

    # EasyEffects no está activo
    if target == def_sink:
        if app_name:
            rutas_app.pop(app_name, None)
    elif app_name:
        rutas_app[app_name] = target
    _guardar_rutas_state({"excluidas_ee": list(excluidas), "rutas_app": rutas_app})
    _limpiar_metadata_nodo(object_id)
    rc, _, err = _run(["pactl", "move-sink-input", str(idx), target], timeout=2.5)
    return {"ok": rc == 0, "mensaje": f"{app_name or 'App'} → {short_target}" if rc == 0 else (err.strip() or "No se pudo mover la app")}


def cmd_sync_routes() -> dict:
    info = _pactl_json("info", fallback={})
    sinks = _pactl_json("list", "sinks", fallback=[])
    sinks_fisicos = [s for s in sinks if not _es_sink_virtual(s)]
    if not sinks_fisicos:
        return {"ok": False, "mensaje": "No hay salidas físicas disponibles"}

    fisicos_names = {s.get("name", "") for s in sinks_fisicos}
    def_sink = info.get("default_sink_name") or ""
    reparados = 0

    if def_sink not in fisicos_names:
        # Si estaba apuntando a un sink virtual (ej. easyeffects_sink), priorizar Bluetooth activo o primera salida física
        bt_sinks = [s for s in sinks_fisicos if _clasificar_dispositivo(s) == "bluetooth"]
        elegido = (bt_sinks[0] if bt_sinks else sinks_fisicos[0]).get("name", "")
        rc, _, _ = _run(["pactl", "set-default-sink", elegido], timeout=3.0)
        if rc == 0:
            def_sink = elegido
            reparados += 1

    # Limpiar rutas fijas cuyos dispositivos ya no existen
    state = _cargar_rutas_state()
    rutas_validas = {k: v for k, v in state["rutas_app"].items() if v in fisicos_names}
    if len(rutas_validas) != len(state["rutas_app"]):
        excl_limpias = [x for x in state["excluidas_ee"] if x in rutas_validas]
        state = {"excluidas_ee": excl_limpias, "rutas_app": rutas_validas}
        _guardar_rutas_state(state)
        if any((s.get("name") or "") == "easyeffects_sink" for s in sinks):
            _aplicar_perfil_ee(excluidas=excl_limpias)
        reparados += 1

    reparados += _alinear_easyeffects(def_sink)

    # Confirmar si EasyEffects quedó enlazado al default_sink
    _, raw, _ = _run(["pw-link", "-l"], timeout=2.0)
    ee_dest = _ee_destinos(_parse_pw_links(raw), fisicos_names)
    ee_ok = bool(ee_dest and ee_dest[0] == def_sink)

    sink_by_idx = {s.get("index"): s.get("name", "") for s in sinks}
    rutas_app = state["rutas_app"]
    for si in _pactl_json("list", "sink-inputs", fallback=[]):
        if _es_stream_interno(si):
            continue
        props = si.get("properties") or {}
        app_name = props.get("application.name") or props.get("node.name") or ""
        cur = sink_by_idx.get(si.get("sink"), "")
        destino_fijo = rutas_app.get(app_name)
        if destino_fijo and destino_fijo in fisicos_names:
            if cur == destino_fijo:
                continue
            _limpiar_metadata_nodo(props.get("object.id"))
            rc_f, _, _ = _run(["pactl", "move-sink-input", str(si["index"]), destino_fijo], timeout=2.0)
            if rc_f == 0:
                reparados += 1
            continue
        if cur == def_sink:
            continue
        if cur == "easyeffects_sink" and ee_ok:
            continue
        rc_m, _, _ = _run(["pactl", "move-sink-input", str(si["index"]), def_sink], timeout=2.0)
        if rc_m == 0:
            reparados += 1

    msg = "Rutas sincronizadas correctamente" if reparados == 0 else f"Rutas reparadas ({reparados} ajuste(s))"
    return {"ok": True, "reparados": reparados, "mensaje": msg}


def cmd_move_all_apps(target_sink: str) -> dict:
    sinks = _pactl_json("list", "sinks", fallback=[])
    if not any(s.get("name") == target_sink for s in sinks):
        return {"ok": False, "mensaje": "Salida destino no encontrada"}

    fisicos_names = {s.get("name", "") for s in sinks if not _es_sink_virtual(s)}
    ee_sink_present = any((s.get("name") or "") == "easyeffects_sink" for s in sinks)
    _, raw, _ = _run(["pw-link", "-l"], timeout=2.0)
    ee_dest = _ee_destinos(_parse_pw_links(raw), fisicos_names) if ee_sink_present else []
    ee_routed_to = ee_dest[0] if ee_dest else ""

    sink_inputs = [si for si in _pactl_json("list", "sink-inputs", fallback=[]) if not _es_stream_interno(si)]

    if ee_sink_present and target_sink == ee_routed_to:
        _guardar_rutas_state({"excluidas_ee": [], "rutas_app": {}})
        _aplicar_perfil_ee(excluidas=[])
        destino_real = "easyeffects_sink"
    elif ee_sink_present and target_sink != ee_routed_to:
        excl = []
        rutas_app = {}
        for si in sink_inputs:
            props = si.get("properties") or {}
            an = props.get("application.name") or props.get("node.name") or ""
            nn = props.get("node.name") or ""
            if an:
                excl.append(an)
                rutas_app[an] = target_sink
            if nn and nn != an:
                excl.append(nn)
        _guardar_rutas_state({"excluidas_ee": excl, "rutas_app": rutas_app})
        _aplicar_perfil_ee(excluidas=excl)
        time.sleep(0.15)
        destino_real = target_sink
    else:
        _guardar_rutas_state({"excluidas_ee": [], "rutas_app": {}})
        destino_real = target_sink

    movidas = 0
    for si in sink_inputs:
        props = si.get("properties") or {}
        _limpiar_metadata_nodo(props.get("object.id"))
        rc, _, _ = _run(["pactl", "move-sink-input", str(si["index"]), destino_real], timeout=2.0)
        if rc == 0:
            movidas += 1
    return {"ok": True, "mensaje": f"{movidas} app(s) movida(s)" if movidas else "No había apps activas para mover"}


def generar_wav_prueba(canal: str, sample_rate: int = 48000, duracion: float = 0.36) -> bytes:
    """Genera un WAV estéreo PCM 16-bit limpio (chime suave) en el canal solicitado."""
    n_samples = int(sample_rate * duracion)
    frames = array.array("h")
    amp = 0.28 * 32767.0
    freq1 = 523.25  # C5
    freq2 = 659.25  # E5
    fade_len = max(1, int(sample_rate * 0.035))

    for i in range(n_samples):
        if i < fade_len:
            env = 0.5 * (1.0 - math.cos(math.pi * i / fade_len))
        elif i > n_samples - fade_len:
            env = 0.5 * (1.0 - math.cos(math.pi * (n_samples - i) / fade_len))
        else:
            env = math.exp(-2.8 * (i / n_samples))
        t = i / sample_rate
        s = (0.65 * math.sin(2.0 * math.pi * freq1 * t) + 0.35 * math.sin(2.0 * math.pi * freq2 * t)) * env * amp
        val = max(-32767, min(32767, int(round(s))))
        left = val if canal in ("left", "both") else 0
        right = val if canal in ("right", "both") else 0
        frames.append(left)
        frames.append(right)

    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        tmp_path = tf.name
    try:
        with wave.open(tmp_path, "wb") as wf:
            wf.setnchannels(2)
            wf.setsampwidth(2)
            wf.setframerate(sample_rate)
            wf.writeframes(frames.tobytes())
        return Path(tmp_path).read_bytes()
    finally:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass


def cmd_test_tone(sink: str, canal: str) -> dict:
    if canal not in ("left", "right", "both"):
        return {"ok": False, "mensaje": "Canal inválido"}
    wav_bytes = generar_wav_prueba(canal)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        tf.write(wav_bytes)
        tmp_path = tf.name
    try:
        rc, _, err = _run(["pw-play", "--target", sink, tmp_path], timeout=5.0)
        if rc != 0:
            rc2, _, err2 = _run(["paplay", "--device", sink, tmp_path], timeout=5.0)
            if rc2 != 0:
                return {"ok": False, "mensaje": (err2 or err).strip() or "No se pudo reproducir el tono"}
        label = {"left": "Izquierdo", "right": "Derecho", "both": "Estéreo"}[canal]
        return {"ok": True, "mensaje": f"Prueba: canal {label}"}
    finally:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass


def cmd_watch() -> int:
    """Emite JSON inicial y actualiza reactivamente con pactl subscribe (0% polling)."""
    _set_pdeathsig()
    stop = False
    sub_proc: subprocess.Popen | None = None

    def _stop(_sig, _frame) -> None:
        nonlocal stop
        stop = True
        if sub_proc and sub_proc.poll() is None:
            sub_proc.terminate()

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    ultimo = ""
    try:
        estado = build_state()
        ultimo = json.dumps(estado, separators=(",", ":"), ensure_ascii=False)
        print(ultimo, flush=True)

        sub_proc = subprocess.Popen(
            ["pactl", "subscribe"],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            text=True,
            bufsize=1,
        )
        assert sub_proc.stdout is not None
        fd = sub_proc.stdout.fileno()
        pendiente = False
        ultimo_evento = 0.0

        while not stop and sub_proc.poll() is None:
            timeout = 0.12 if pendiente else 1.5
            rlist, _, _ = select.select([fd], [], [], timeout)
            if rlist:
                line = sub_proc.stdout.readline()
                if not line:
                    break
                low = line.lower()
                if " on client " in low or " on sample_cache " in low:
                    continue
                pendiente = True
                ultimo_evento = time.monotonic()
                continue
            if pendiente and (time.monotonic() - ultimo_evento >= 0.10):
                pendiente = False
                nuevo = json.dumps(build_state(), separators=(",", ":"), ensure_ascii=False)
                if nuevo != ultimo:
                    ultimo = nuevo
                    print(nuevo, flush=True)
    except (BrokenPipeError, KeyboardInterrupt):
        return 0
    finally:
        if sub_proc and sub_proc.poll() is None:
            sub_proc.terminate()
            try:
                sub_proc.wait(timeout=1.0)
            except subprocess.TimeoutExpired:
                sub_proc.kill()
    return 0


def _rms_to_level(data: bytes) -> float:
    n = len(data) // 2
    if n <= 0:
        return 0.0
    samples = struct.unpack(f"<{n}h", data[: n * 2])
    sum_sq = 0.0
    for s in samples:
        sum_sq += s * s
    rms = math.sqrt(sum_sq / n) / 32768.0
    if rms <= 1e-4:
        return 0.0
    db = 20.0 * math.log10(rms)
    # Mapear -54 dBFS..0 dBFS -> 0.0..1.0
    return max(0.0, min(1.0, (db + 54.0) / 54.0))


def cmd_meters(sink_monitor: str, source_name: str = "") -> int:
    """Stream de niveles VU en tiempo real. Termina de inmediato al cerrarse el panel."""
    _set_pdeathsig()
    stop = False
    procs: list[subprocess.Popen] = []
    levels = {"out": 0.0, "in": 0.0}

    def _stop(_sig, _frame) -> None:
        nonlocal stop
        stop = True
        for p in procs:
            if p.poll() is None:
                p.terminate()

    signal.signal(signal.SIGTERM, _stop)
    signal.signal(signal.SIGINT, _stop)

    def lector(device: str, key: str) -> None:
        cmd = [
            "parec",
            f"--device={device}",
            "--format=s16le",
            f"--rate={RATE_METER}",
            "--channels=1",
            "--latency-msec=60",
            "--client-name=orion-audio-meter",
        ]
        try:
            p = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        except OSError:
            return
        procs.append(p)
        assert p.stdout is not None
        while not stop and p.poll() is None:
            buf = p.stdout.read(CHUNK_BYTES)
            if not buf:
                break
            lvl = _rms_to_level(buf)
            # Ataque instantáneo, decaimiento suave
            levels[key] = lvl if lvl > levels[key] else (levels[key] * 0.72 + lvl * 0.28)

    threads: list[threading.Thread] = []
    if sink_monitor:
        t = threading.Thread(target=lector, args=(sink_monitor, "out"), daemon=True)
        t.start()
        threads.append(t)
    if source_name:
        t2 = threading.Thread(target=lector, args=(source_name, "in"), daemon=True)
        t2.start()
        threads.append(t2)

    try:
        while not stop:
            print(
                json.dumps({"out": round(levels["out"], 3), "in": round(levels["in"], 3)}, separators=(",", ":")),
                flush=True,
            )
            time.sleep(0.055)
    except (BrokenPipeError, KeyboardInterrupt):
        return 0
    finally:
        stop = True
        for p in procs:
            if p.poll() is None:
                p.terminate()
        for p in procs:
            try:
                p.wait(timeout=0.8)
            except subprocess.TimeoutExpired:
                p.kill()
    return 0


def _emit(obj: dict) -> int:
    print(json.dumps(obj, ensure_ascii=False), flush=True)
    return 0 if obj.get("ok") else 1


def main(argv: list[str]) -> int:
    if len(argv) < 2:
        return _emit({"ok": False, "mensaje": "Falta subcomando"})
    cmd = argv[1]
    args = argv[2:]

    if cmd == "estado":
        print(json.dumps(build_state(), ensure_ascii=False))
        return 0
    if cmd == "watch":
        return cmd_watch()
    if cmd == "meters":
        mon = args[0] if args else ""
        src = args[1] if len(args) > 1 else ""
        return cmd_meters(mon, src)
    if cmd == "set-default-sink" and args:
        return _emit(cmd_set_default_sink(args[0]))
    if cmd == "set-default-source" and args:
        return _emit(cmd_set_default_source(args[0]))
    if cmd == "set-sink-vol" and len(args) >= 2:
        return _emit(cmd_set_sink_vol(args[0], args[1], args[2] if len(args) > 2 else None))
    if cmd == "set-sink-balance" and len(args) >= 2:
        return _emit(cmd_set_sink_balance(args[0], args[1]))
    if cmd == "toggle-sink-mute" and args:
        rc, _, err = _run(["pactl", "set-sink-mute", args[0], "toggle"], timeout=2.0)
        return _emit({"ok": rc == 0, "mensaje": "" if rc == 0 else err.strip()})
    if cmd == "set-sink-port" and len(args) >= 2:
        rc, _, err = _run(["pactl", "set-sink-port", args[0], args[1]], timeout=2.5)
        return _emit({"ok": rc == 0, "mensaje": "Puerto actualizado" if rc == 0 else (err.strip() or "Error al cambiar puerto")})
    if cmd == "set-source-vol" and len(args) >= 2:
        pct = max(0, min(150, int(round(float(args[1])))))
        rc, _, err = _run(["pactl", "set-source-volume", args[0], f"{pct}%"], timeout=2.0)
        return _emit({"ok": rc == 0, "mensaje": "" if rc == 0 else err.strip()})
    if cmd == "toggle-source-mute" and args:
        rc, _, err = _run(["pactl", "set-source-mute", args[0], "toggle"], timeout=2.0)
        return _emit({"ok": rc == 0, "mensaje": "" if rc == 0 else err.strip()})
    if cmd == "set-source-port" and len(args) >= 2:
        rc, _, err = _run(["pactl", "set-source-port", args[0], args[1]], timeout=2.5)
        return _emit({"ok": rc == 0, "mensaje": "Puerto de entrada actualizado" if rc == 0 else (err.strip() or "Error al cambiar puerto")})
    if cmd == "set-card-profile" and len(args) >= 2:
        return _emit(cmd_set_card_profile(args[0], args[1]))
    if cmd == "set-app-vol" and len(args) >= 3:
        kind, idx, pct_s = args[0], args[1], args[2]
        pct = max(0, min(150, int(round(float(pct_s)))))
        p_cmd = "set-sink-input-volume" if kind == "out" else "set-source-output-volume"
        rc, _, err = _run(["pactl", p_cmd, idx, f"{pct}%"], timeout=2.0)
        return _emit({"ok": rc == 0, "mensaje": "" if rc == 0 else err.strip()})
    if cmd == "toggle-app-mute" and len(args) >= 2:
        kind, idx = args[0], args[1]
        p_cmd = "set-sink-input-mute" if kind == "out" else "set-source-output-mute"
        rc, _, err = _run(["pactl", p_cmd, idx, "toggle"], timeout=2.0)
        return _emit({"ok": rc == 0, "mensaje": "" if rc == 0 else err.strip()})
    if cmd == "move-app" and len(args) >= 3:
        return _emit(cmd_move_app(args[0], args[1], args[2]))
    if cmd == "aplicar-perfil-ee":
        base = args[0] if args else None
        ok, err = _aplicar_perfil_ee(base_profile=base)
        return _emit({"ok": ok, "mensaje": err if not ok else "Perfil aplicado"})
    if cmd == "move-all-apps" and args:
        return _emit(cmd_move_all_apps(args[0]))
    if cmd == "easyeffects" and args:
        return _emit(cmd_easyeffects(args[0]))
    if cmd == "sync-routes":
        return _emit(cmd_sync_routes())
    if cmd == "test-tone" and len(args) >= 2:
        return _emit(cmd_test_tone(args[0], args[1]))

    return _emit({"ok": False, "mensaje": f"Comando desconocido: {cmd}"})


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
