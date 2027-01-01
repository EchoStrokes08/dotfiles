#!/usr/bin/env bash
# orion-bench.sh: diagnóstico y métricas reales del sistema ORION en una vista compacta.
set -u

B=$'\e[1m'; NAR=$'\e[38;2;245;158;45m'; AZU=$'\e[38;2;78;180;235m'
VER=$'\e[38;2;169;207;84m'; AMA=$'\e[38;2;236;197;79m'; ROJ=$'\e[38;2;255;85;92m'
GRI=$'\e[38;2;154;164;178m'; R=$'\e[0m'

sec() { printf '\n%s▸ %s%s\n' "$NAR$B" "$*" "$R"; }
kv()  { printf '  %s%-22s%s %s\n' "$GRI" "$1" "$R" "$2"; }

printf '%s╭──────────────────────────────────────────────────────╮%s\n' "$AZU" "$R"
printf '%s│%s  %sORION · Diagnóstico y rendimiento%s                    %s│%s\n' "$AZU" "$R" "$B$NAR" "$R" "$AZU" "$R"
printf '%s╰──────────────────────────────────────────────────────╯%s\n' "$AZU" "$R"

# 1. Kernel y energía
sec "Kernel y energía"
KVER=$(uname -r)
kv "Kernel activo" "$KVER"
if [ -r /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver ]; then
    DRV=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver)
    GOV=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo "n/d")
    EPP=$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo "n/d")
    kv "CPU scaling" "$DRV · gov=$GOV · epp=$EPP"
fi
if [ -r /run/juego-potencia.estado ]; then
    JP_RYZ=$(awk -F= '/^ryzenadj=/{print $2}' /run/juego-potencia.estado)
    JP_ACC=$(awk -F= '/^accion=/{print $2}' /run/juego-potencia.estado)
    JP_PER=$(awk -F= '/^perfil_plataforma=/{print $2}' /run/juego-potencia.estado)
    COLOR_RYZ=$VER; [ "$JP_RYZ" = "no_disponible" ] && COLOR_RYZ=$AMA
    kv "juego-potencia" "accion=$JP_ACC · perfil=$JP_PER · ryzenadj=${COLOR_RYZ}${JP_RYZ}${R}"
fi
if command -v dkms >/dev/null 2>&1; then
    DKMS=$(dkms status 2>/dev/null | tr '\n' '; ')
    kv "DKMS" "${DKMS:-ninguno}"
fi
if [ -r /sys/kernel/sched_ext/root/ops ]; then
    SCX=$(cat /sys/kernel/sched_ext/root/ops 2>/dev/null || echo "activo")
    kv "sched-ext" "${VER}${SCX}${R}"
elif [ -d /sys/kernel/sched_ext ]; then
    kv "sched-ext" "${AMA}disponible (inactivo)${R}"
else
    kv "sched-ext" "${GRI}no disponible en este kernel${R}"
fi
if command -v aa-enabled >/dev/null 2>&1 && aa-enabled --quiet 2>/dev/null; then
    kv "AppArmor" "${VER}activo${R}"
elif [ "$(cat /sys/module/apparmor/parameters/enabled 2>/dev/null)" = "Y" ]; then
    kv "AppArmor" "${VER}activo${R}"
else
    kv "AppArmor" "${AMA}inactivo${R}"
fi

# 2. Arranque
sec "Arranque (systemd-analyze)"
if command -v systemd-analyze >/dev/null 2>&1; then
    kv "Resumen" "$(systemd-analyze time 2>/dev/null | head -n1)"
    systemd-analyze blame 2>/dev/null | grep -E '\.service$' | head -n 3 | while read -r linea; do
        kv "  top servicio" "$linea"
    done
fi

# 3. Quickshell y capas Wayland
sec "Quickshell y Hyprland"
QSPID=$(pgrep -x qs | head -n1 || true)
if [ -n "$QSPID" ]; then
    RSS=$(awk '/^VmRSS:/{printf "%.0f MiB", $2/1024}' "/proc/$QSPID/status" 2>/dev/null || echo "?")
    PSS=$(awk '/^Pss:/{printf "%.0f MiB", $2/1024}' "/proc/$QSPID/smaps_rollup" 2>/dev/null || echo "?")
    QSG=$(ps -L -p "$QSPID" -o comm= 2>/dev/null | grep -c '^QSGRenderThread$' || echo 0)
    QCPU=$(ps -p "$QSPID" -o %cpu= 2>/dev/null | xargs || echo "?")
    kv "qs (PID $QSPID)" "RSS $RSS · PSS $PSS · CPU ${QCPU}% · QSGRenderThread: $QSG"
else
    kv "qs" "${ROJ}no está en ejecución${R}"
fi
if command -v hyprctl >/dev/null 2>&1; then
    CAPAS=$(hyprctl layers 2>/dev/null | grep -c 'namespace:' || echo 0)
    NAMES=$(hyprctl layers 2>/dev/null | awk -F'namespace: ' '/namespace:/{print $2}' | cut -d',' -f1 | tr '\n' ' ')
    ERRS=$(hyprctl configerrors 2>/dev/null | xargs)
    kv "Capas Wayland ($CAPAS)" "$NAMES"
    if [ -z "$ERRS" ]; then
        kv "Hyprland configerrors" "${VER}ninguno${R}"
    else
        kv "Hyprland configerrors" "${ROJ}$ERRS${R}"
    fi
fi
HYPID=$(pgrep -x Hyprland | head -n1 || true)
if [ -n "$HYPID" ]; then
    HRSS=$(awk '/^VmRSS:/{printf "%.0f MiB", $2/1024}' "/proc/$HYPID/status" 2>/dev/null || echo "?")
    HCPU=$(ps -p "$HYPID" -o %cpu= 2>/dev/null | xargs || echo "?")
    kv "Hyprland (PID $HYPID)" "RSS $HRSS · CPU ${HCPU}%"
fi

# 4. GPU Radeon
sec "GPU y gráficos"
for card in /sys/class/drm/card[0-9]*; do
    [ -r "$card/device/mem_info_vram_total" ] || continue
    VT=$(( $(cat "$card/device/mem_info_vram_total") / 1048576 ))
    VU=$(( $(cat "$card/device/mem_info_vram_used") / 1048576 ))
    GTT=$(( $(cat "$card/device/mem_info_gtt_used" 2>/dev/null || echo 0) / 1048576 ))
    SCLK=$(grep '\*' "$card/device/pp_dpm_sclk" 2>/dev/null | awk '{print $2}' || echo "n/d")
    PCT=$(( VU * 100 / (VT > 0 ? VT : 1) ))
    CV=$VER; [ "$PCT" -ge 85 ] && CV=$AMA; [ "$PCT" -ge 95 ] && CV=$ROJ
    kv "VRAM ($(basename "$card"))" "${CV}${VU} / ${VT} MiB (${PCT}%)${R} · GTT ${GTT} MiB · sclk $SCLK"
    break
done
if command -v sensors >/dev/null 2>&1; then
    TCTL=$(sensors 2>/dev/null | awk '/Tctl:/{print $2; exit}')
    PPT=$(sensors 2>/dev/null | awk '/PPT:/{print $2, $3; exit}')
    EDGE=$(sensors 2>/dev/null | awk '/edge:/{print $2; exit}')
    kv "Térmicas" "CPU ${TCTL:-n/d} · GPU ${EDGE:-n/d} · PPT ${PPT:-n/d}"
fi

# 5. Memoria y zram
sec "Memoria y zram"
kv "RAM" "$(free -h | awk '/^Mem:/{print $3 " usada / " $2 " total (" $7 " disponible)"}')"
if command -v zramctl >/dev/null 2>&1; then
    ZR=$(zramctl --noheadings --output NAME,ALGORITHM,DISKSIZE,DATA,COMPR 2>/dev/null | head -n1)
    kv "zram" "${ZR:-no activa}"
fi
if [ -r /sys/module/zswap/parameters/enabled ]; then
    ZS=$(cat /sys/module/zswap/parameters/enabled 2>/dev/null || echo "?")
    if [ "$ZS" = "Y" ]; then kv "zswap" "${AMA}activo (Y — revisar zswap.enabled=0)${R}"
    else kv "zswap" "${VER}desactivado ($ZS)${R}"; fi
fi

# 6. Shell Zsh
sec "Zsh startup"
if command -v zsh >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    TSTR=$(python3 -c '
import subprocess, time
ms = []
for _ in range(3):
    t0 = time.perf_counter()
    subprocess.run(["zsh", "-i", "-c", "exit"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    ms.append((time.perf_counter() - t0) * 1000)
print(f"{min(ms):.1f} ms min · {sum(ms)/len(ms):.1f} ms media ({[round(x,1) for x in ms]})")
')
    kv "zsh -i -c exit" "$TSTR"
fi

# 7. Estabilidad y salud
sec "Estabilidad"
FSYS=$(systemctl --failed --no-legend --plain 2>/dev/null | wc -l)
FUSR=$(systemctl --user --failed --no-legend --plain 2>/dev/null | wc -l)
CSYS=$VER; (( FSYS + FUSR > 0 )) && CSYS=$ROJ
kv "Unidades fallidas" "${CSYS}sistema=$FSYS · usuario=$FUSR${R}"
CDUMPS=$(coredumpctl list --since="-24h" --no-pager --no-legend 2>/dev/null | wc -l || echo 0)
CCD=$VER; (( CDUMPS >= 3 )) && CCD=$AMA; (( CDUMPS >= 10 )) && CCD=$ROJ
kv "Coredumps (24 h)" "${CCD}${CDUMPS}${R}"
LOC_WARN=$(locale 2>&1 >/dev/null | head -n1)
if [ -z "$LOC_WARN" ]; then
    kv "Locale" "${VER}ok (${LANG:-C.UTF-8})${R}"
else
    kv "Locale" "${AMA}${LOC_WARN}${R}"
fi
if command -v resolvectl >/dev/null 2>&1; then
    RPROTO=$(resolvectl status 2>/dev/null | awk -F'Protocols:' '/Global/{getline; print; exit}')
    if grep -q -- '+LLMNR' <<<"$RPROTO"; then
        kv "LLMNR" "${AMA}activo (puerto 5355)${R}"
    elif grep -q -- '-LLMNR' <<<"$RPROTO"; then
        kv "LLMNR" "${VER}desactivado${R}"
    fi
fi
RESP_ULT="${XDG_STATE_HOME:-$HOME/.local/state}/respaldo/ultima"
if [ -r "$RESP_ULT" ]; then
    RTS=$(cat "$RESP_ULT" 2>/dev/null || echo 0)
    if [[ "$RTS" =~ ^[0-9]+$ ]] && [ "$RTS" -gt 0 ]; then
        REDAD=$(( $(date +%s) - RTS ))
        if [ "$REDAD" -lt 7200 ]; then RTXT="hace $((REDAD / 60)) min"
        elif [ "$REDAD" -lt 172800 ]; then RTXT="hace $((REDAD / 3600)) h"
        else RTXT="hace $((REDAD / 86400)) días"; fi
        kv "Respaldo GitHub" "${VER}${RTXT}${R}"
    fi
else
    kv "Respaldo GitHub" "${AMA}sin registro aún${R}"
fi
MEM_DB="${XDG_CACHE_HOME:-$HOME/.cache}/brujula/memoria.db"
if [ -r "$MEM_DB" ] && command -v python3 >/dev/null 2>&1; then
    TROZOS=$(python3 -c 'import sqlite3,sys; c=sqlite3.connect(f"file:{sys.argv[1]}?mode=ro",uri=True); print(c.execute("SELECT COUNT(*) FROM trozos").fetchone()[0])' "$MEM_DB" 2>/dev/null || echo "?")
    CM="$VER"; [ "$TROZOS" = "0" ] && CM="$AMA"
    kv "Memoria IA" "${CM}${TROZOS} trozos${R}"
fi
if systemctl is-active --quiet tailscaled 2>/dev/null; then
    TS_ST=$(tailscale status 2>&1 | head -n1 || true)
    if grep -qi "logged out" <<<"$TS_ST"; then kv "tailscaled" "${AMA}activo pero deslogueado${R}"
    else kv "tailscaled" "${VER}activo${R}"; fi
else
    kv "tailscaled" "${GRI}inactivo${R}"
fi
printf '\n'
