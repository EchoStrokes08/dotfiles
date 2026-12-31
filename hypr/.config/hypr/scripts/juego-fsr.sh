#!/usr/bin/env bash
# Envoltorio para las opciones de lanzamiento de Steam:
#     ~/.config/hypr/scripts/juego-fsr.sh %command%
# Con gamescope, el juego se dibuja a 1280×720 y se reescala con FSR a la pantalla (menos trabajo para la
# gráfica, imagen nítida). Sin gamescope instalado, se lanza normal. Siempre con gamemode.
# Opciones por variables de entorno:
#   FSR_RES=960x540       Más FPS (resolución original: native)
#   FSR_FPS=60            Límite de FPS en gamescope (0 = sin límite)
#   FSR_TEARING=0|1       --immediate-flips (por defecto 1 = menor latencia)
#   FSR_SHARPNESS=0..20   Nitidez FSR (0 = máxima, 20 = mínima; vacío = valor de gamescope)
#   FSR_RT=auto|0|1       --rt (auto = solo si gamescope tiene cap_sys_nice)
#   FSR_VRR=auto|0|1      --adaptive-sync (auto = solo si el monitor enfocado tiene vrr activo)
set -uo pipefail
res="${FSR_RES:-1280x720}"
fps="${FSR_FPS:-0}"
tearing="${FSR_TEARING:-1}"
sharpness="${FSR_SHARPNESS:-}"
rt="${FSR_RT:-auto}"
vrr="${FSR_VRR:-auto}"

if (( $# == 0 )); then
    echo "Uso: $0 ejecutable [argumentos…]" >&2
    exit 2
fi
if [[ "$res" != native && ! "$res" =~ ^[1-9][0-9]{1,4}x[1-9][0-9]{1,4}$ ]]; then
    echo "FSR_RES debe ser native o una resolución como 1280x720" >&2
    exit 2
fi
if [[ ! "$fps" =~ ^[0-9]{1,4}$ ]]; then
    echo "FSR_FPS debe ser un entero entre 0 y 9999 (0 = sin límite)" >&2
    exit 2
fi
if [[ "$tearing" != 0 && "$tearing" != 1 ]]; then
    echo "FSR_TEARING debe ser 0 o 1" >&2
    exit 2
fi
if [[ -n "$sharpness" && ( ! "$sharpness" =~ ^[0-9]{1,2}$ || $(( 10#$sharpness )) -gt 20 ) ]]; then
    echo "FSR_SHARPNESS debe ser un entero entre 0 y 20" >&2
    exit 2
fi
if [[ "$rt" != auto && "$rt" != 0 && "$rt" != 1 ]]; then
    echo "FSR_RT debe ser auto, 0 o 1" >&2
    exit 2
fi
if [[ "$vrr" != auto && "$vrr" != 0 && "$vrr" != 1 ]]; then
    echo "FSR_VRR debe ser auto, 0 o 1" >&2
    exit 2
fi

export AMD_VULKAN_ICD="${AMD_VULKAN_ICD:-RADV}"
export MESA_SHADER_CACHE_MAX_SIZE="${MESA_SHADER_CACHE_MAX_SIZE:-12G}"
if [ -e /dev/ntsync ]; then
    export PROTON_USE_NTSYNC="${PROTON_USE_NTSYNC:-1}"
fi

if [[ "$res" == native ]]; then exec gamemoderun "$@"; fi

gamescope_bin=$(command -v gamescope 2>/dev/null || true)
if [ -n "$gamescope_bin" ]; then
    read -r W H MON_VRR < <(hyprctl monitors -j 2>/dev/null | python3 -c '
import json, sys
m = [x for x in json.load(sys.stdin) if x["focused"]][0]
assert int(m["width"]) > 0 and int(m["height"]) > 0
print(int(m["width"]), int(m["height"]), 1 if m.get("vrr") else 0)' 2>/dev/null || echo "1920 1080 0")
    extras=()
    if (( 10#$fps > 0 )); then extras+=(-r "$fps"); fi
    if [[ -n "$sharpness" ]]; then extras+=(--sharpness "$(( 10#$sharpness ))"); fi
    if [[ "$tearing" == 1 ]]; then extras+=(--immediate-flips); fi
    if [[ "$rt" == 1 ]]; then
        extras+=(--rt)
    elif [[ "$rt" == auto ]] && command -v getcap >/dev/null 2>&1 \
         && getcap "$gamescope_bin" 2>/dev/null | grep -q 'cap_sys_nice'; then
        extras+=(--rt)
    fi
    if [[ "$vrr" == 1 || ( "$vrr" == auto && "${MON_VRR:-0}" == 1 ) ]]; then
        extras+=(--adaptive-sync)
    fi
    # gamescope con cap_sys_nice (AT_SECURE=1) hace que ld.so borre LD_PRELOAD (Steam Overlay).
    # Se limpia antes de gamescope y se reinyecta tras «--» solo para el juego.
    if [[ -n "${LD_PRELOAD:-}" ]]; then
        preload="$LD_PRELOAD"
        exec env -u LD_PRELOAD "$gamescope_bin" -w "${res%x*}" -h "${res#*x}" -W "${W:-1920}" -H "${H:-1080}" "${extras[@]}" \
            -F fsr -f -- env "LD_PRELOAD=$preload" gamemoderun "$@"
    fi
    exec "$gamescope_bin" -w "${res%x*}" -h "${res#*x}" -W "${W:-1920}" -H "${H:-1080}" "${extras[@]}" \
        -F fsr -f -- gamemoderun "$@"
fi
echo "FSR no disponible: falta Gamescope. Se abre el juego sin reescalado, con GameMode." >&2
exec gamemoderun "$@"
