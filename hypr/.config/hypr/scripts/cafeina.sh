#!/usr/bin/env bash
# Modo Cafeína: mantiene la pantalla y el sistema despiertos usando systemd-inhibit.
#   cafeina.sh on [minutos]   activa indefinidamente o por N minutos
#   cafeina.sh off            desactiva y restaura la suspensión normal
#   cafeina.sh toggle         alterna entre encendido y apagado
#   cafeina.sh estado         imprime "on" o "off"
#   cafeina.sh json           imprime el estado completo en JSON
set -uo pipefail
umask 077

RUNTIME="${XDG_RUNTIME_DIR:-/tmp}"
ESTADO="$RUNTIME/orion-cafeina.json"
MARCA="ORION Cafeína"

es_vivo_nuestro() {
    local pid="${1:-}"
    [[ "$pid" =~ ^[0-9]+$ ]] || return 1
    [ -r "/proc/$pid/cmdline" ] || return 1
    tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null | grep -qF "$MARCA"
}

leer_json_actual() {
    python3 - "$ESTADO" <<'PY'
import json, os, sys, time
from pathlib import Path

ruta = Path(sys.argv[1])
def vivo(pid):
    try:
        pid = int(pid)
        if pid <= 1:
            return False
        data = Path(f"/proc/{pid}/cmdline").read_bytes().replace(b"\x00", b" ").decode("utf-8", "ignore")
        return "ORION Cafeína" in data
    except OSError:
        return False

if not ruta.is_file():
    print(json.dumps({"activo": False, "pid": 0, "minutos": 0, "hasta": 0, "restante": 0, "texto": "Desactivado"}, ensure_ascii=False))
    sys.exit(0)

try:
    d = json.loads(ruta.read_text(encoding="utf-8"))
except (OSError, ValueError):
    ruta.unlink(missing_ok=True)
    print(json.dumps({"activo": False, "pid": 0, "minutos": 0, "hasta": 0, "restante": 0, "texto": "Desactivado"}, ensure_ascii=False))
    sys.exit(0)

pid = int(d.get("pid") or 0)
hasta = int(d.get("hasta") or 0)
ahora = int(time.time())
if not vivo(pid) or (hasta > 0 and ahora >= hasta):
    ruta.unlink(missing_ok=True)
    print(json.dumps({"activo": False, "pid": 0, "minutos": 0, "hasta": 0, "restante": 0, "texto": "Desactivado"}, ensure_ascii=False))
    sys.exit(0)

restante = max(0, hasta - ahora) if hasta > 0 else 0
if hasta > 0:
    mins = max(1, (restante + 59) // 60)
    if mins >= 60:
        h, m = divmod(mins, 60)
        texto = f"Activa · {h} h {m} min" if m else f"Activa · {h} h"
    else:
        texto = f"Activa · {mins} min"
else:
    texto = "Activa · indefinido"

print(json.dumps({
    "activo": True,
    "pid": pid,
    "minutos": int(d.get("minutos") or 0),
    "hasta": hasta,
    "restante": restante,
    "texto": texto,
}, ensure_ascii=False))
PY
}

detener_proceso() {
    local pid="${1:-}"
    if es_vivo_nuestro "$pid"; then
        local pgid
        pgid=$(ps -o pgid= -p "$pid" 2>/dev/null | tr -d '[:space:]')
        if [ "$pgid" = "$pid" ]; then
            kill -- "-$pid" 2>/dev/null || kill "$pid" 2>/dev/null || true
        else
            kill "$pid" 2>/dev/null || true
        fi
        for _ in $(seq 10); do
            es_vivo_nuestro "$pid" || break
            sleep 0.05
        done
    fi
    rm -f "$ESTADO"
}

notificar_ui() {
    local mensaje="$1"
    if command -v qs >/dev/null 2>&1; then
        timeout 1 qs ipc call osd mensaje "$mensaje" "f0176" >/dev/null 2>&1 || true
        timeout 1 qs ipc call barra refrescar cafeina >/dev/null 2>&1 || true
    fi
}

cmd="${1:-toggle}"
case "$cmd" in
    json)
        leer_json_actual
        ;;
    estado)
        python3 -c 'import json,sys; print("on" if json.loads(sys.stdin.read())["activo"] else "off")' < <(leer_json_actual)
        ;;
    on)
        mins="${2:-0}"
        if ! [[ "$mins" =~ ^[0-9]+$ ]]; then
            echo "Los minutos deben ser un número entero positivo." >&2
            exit 2
        fi
        actual_pid=$(python3 -c 'import json,sys; print(json.loads(sys.stdin.read())["pid"])' < <(leer_json_actual))
        if [ "$actual_pid" -gt 0 ] 2>/dev/null; then
            detener_proceso "$actual_pid"
        fi
        if [ "$mins" -gt 0 ]; then
            dur=$((mins * 60))
            hasta=$(( $(date +%s) + dur ))
            sleep_arg="$dur"
            aviso="Cafeína activa · ${mins} min"
        else
            hasta=0
            sleep_arg="infinity"
            aviso="Cafeína activa · pantalla despierta"
        fi
        command -v systemd-inhibit >/dev/null 2>&1 || { echo "Falta systemd-inhibit." >&2; exit 1; }
        setsid systemd-inhibit --what=idle:sleep --who="$MARCA" --why="Pantalla siempre despierta" --mode=block sleep "$sleep_arg" </dev/null >/dev/null 2>&1 &
        nuevo_pid=$!
        sleep 0.08
        if ! kill -0 "$nuevo_pid" 2>/dev/null; then
            echo "No se pudo iniciar systemd-inhibit." >&2
            exit 1
        fi
        python3 - "$ESTADO" "$nuevo_pid" "$mins" "$hasta" <<'PY'
import json, sys, time
from pathlib import Path
ruta = Path(sys.argv[1])
datos = {
    "pid": int(sys.argv[2]),
    "inicio": int(time.time()),
    "minutos": int(sys.argv[3]),
    "hasta": int(sys.argv[4]),
}
tmp = ruta.with_suffix(".tmp")
tmp.write_text(json.dumps(datos), encoding="utf-8")
tmp.replace(ruta)
PY
        notificar_ui "$aviso"
        ;;
    off)
        actual_pid=$(python3 -c 'import json,sys; print(json.loads(sys.stdin.read())["pid"])' < <(leer_json_actual))
        if [ "$actual_pid" -gt 0 ] 2>/dev/null; then
            detener_proceso "$actual_pid"
        else
            rm -f "$ESTADO"
        fi
        notificar_ui "Cafeína desactivada"
        ;;
    toggle)
        est=$(python3 -c 'import json,sys; print("on" if json.loads(sys.stdin.read())["activo"] else "off")' < <(leer_json_actual))
        if [ "$est" = "on" ]; then
            exec "$0" off
        else
            exec "$0" on "${2:-0}"
        fi
        ;;
    *)
        echo "uso: cafeina.sh on [minutos] | off | toggle | estado | json" >&2
        exit 2
        ;;
esac
