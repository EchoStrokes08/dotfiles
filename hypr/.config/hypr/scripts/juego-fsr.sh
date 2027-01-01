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
#   FSR_VRR=auto|0|1      --adaptive-sync (auto = vrr activo o vrrCapable con misc:vrr 1|2)
#   FSR_OVERLAY=0|1       Steam Overlay vía LD_PRELOAD (1 = activo, 0 = desactivado para más FPS)
#   FSR_HUD=0|1           MangoHud / mangoapp (1 = mostrar FPS/frametimes/temps si está instalado)
set -uo pipefail

# Cargar overrides persistentes del panel Modo Juego sin usar `source` arbitrario.
# Precedencia: 1) perfil específico juegos/<SteamAppId>.env (si existe),
#              2) variables pasadas explícitamente al lanzar,
#              3) perfil global modo-juego.env, 4) valores por defecto.
if [[ "${ORION_JUEGO_SIN_PERFIL:-0}" != 1 ]]; then
    _orion_cfg="${XDG_CONFIG_HOME:-$HOME/.config}/orion"
    _cargar_env_seguro() {
        local archivo=$1 sobrescribir=$2 linea clave valor
        [ -r "$archivo" ] || return 0
        while IFS= read -r linea || [ -n "$linea" ]; do
            linea=${linea%%#*}
            [[ "$linea" == *=* ]] || continue
            clave=${linea%%=*}; clave=${clave//[[:space:]]/}
            valor=${linea#*=}; valor=${valor#"${valor%%[![:space:]]*}"}; valor=${valor%"${valor##*[![:space:]]}"}
            case "$clave" in
                FSR_RES|FSR_FPS|FSR_TEARING|FSR_SHARPNESS|FSR_RT|FSR_VRR|FSR_OVERLAY|FSR_HUD)
                    if [[ "$sobrescribir" == 1 || -z "${!clave+x}" ]]; then
                        printf -v "$clave" '%s' "$valor"
                    fi ;;
            esac
        done < "$archivo"
    }
    _cargar_env_seguro "$_orion_cfg/modo-juego.env" 0
    _steam_appid="${SteamAppId:-${STEAM_COMPAT_APP_ID:-}}"
    if [[ "$_steam_appid" =~ ^[1-9][0-9]*$ ]]; then
        _cargar_env_seguro "$_orion_cfg/juegos/${_steam_appid}.env" 1
    fi
fi

res="${FSR_RES:-1280x720}"
fps="${FSR_FPS:-0}"
tearing="${FSR_TEARING:-1}"
sharpness="${FSR_SHARPNESS:-}"
rt="${FSR_RT:-auto}"
vrr="${FSR_VRR:-auto}"
overlay="${FSR_OVERLAY:-1}"
hud="${FSR_HUD:-0}"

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
if [[ "$overlay" != 0 && "$overlay" != 1 ]]; then
    echo "FSR_OVERLAY debe ser 0 o 1" >&2
    exit 2
fi
if [[ "$hud" != 0 && "$hud" != 1 ]]; then
    echo "FSR_HUD debe ser 0 o 1" >&2
    exit 2
fi

export AMD_VULKAN_ICD="${AMD_VULKAN_ICD:-RADV}"
export MESA_SHADER_CACHE_MAX_SIZE="${MESA_SHADER_CACHE_MAX_SIZE:-12G}"
export MESA_GLSL_CACHE_MAX_SIZE="${MESA_GLSL_CACHE_MAX_SIZE:-12G}"
export mesa_glthread="${mesa_glthread:-true}"
export PROTON_ENABLE_NVAPI="${PROTON_ENABLE_NVAPI:-0}"
export WINEDEBUG="${WINEDEBUG:--all}"
export DXVK_LOG_LEVEL="${DXVK_LOG_LEVEL:-none}"
export VKD3D_DEBUG="${VKD3D_DEBUG:-none}"
if [ -e /dev/ntsync ]; then
    export PROTON_USE_NTSYNC="${PROTON_USE_NTSYNC:-1}"
fi

if [[ "$res" == native ]]; then
    cmd=("$@")
    if [[ "$hud" == 1 ]] && command -v mangohud >/dev/null 2>&1; then
        cmd=(mangohud "${cmd[@]}")
    fi
    if [[ "$overlay" == 0 ]]; then
        exec env -u LD_PRELOAD gamemoderun "${cmd[@]}"
    fi
    exec gamemoderun "${cmd[@]}"
fi

gamescope_bin=$(command -v gamescope 2>/dev/null || true)
if [ -n "$gamescope_bin" ]; then
    read -r W H MON_VRR MON_VRR_CAPABLE < <(hyprctl monitors -j 2>/dev/null | python3 -c '
import json, sys
m = [x for x in json.load(sys.stdin) if x["focused"]][0]
assert int(m["width"]) > 0 and int(m["height"]) > 0
vrr_cap = 1 if m.get("hardwareDetails", {}).get("vrrCapable") else 0
print(int(m["width"]), int(m["height"]), 1 if m.get("vrr") else 0, vrr_cap)' 2>/dev/null || echo "1920 1080 0 0")
    if [[ "$vrr" == auto && "${MON_VRR:-0}" == 0 && "${MON_VRR_CAPABLE:-0}" == 1 ]]; then
        misc_vrr=$(hyprctl getoption misc:vrr 2>/dev/null | awk '/^int:/ { print $2; exit }')
        if [[ "$misc_vrr" == 1 || "$misc_vrr" == 2 ]]; then
            MON_VRR=1
        fi
    fi
    extras=()
    if (( 10#$fps > 0 )); then extras+=(-r "$fps"); fi
    if [[ -n "$sharpness" ]]; then extras+=(--sharpness "$(( 10#$sharpness ))"); fi
    if [[ "$tearing" == 1 ]]; then extras+=(--immediate-flips); fi
    if [[ "$hud" == 1 ]] && command -v mangoapp >/dev/null 2>&1; then
        extras+=(--mangoapp)
    fi
    if [[ "$rt" == 1 ]]; then
        extras+=(--rt)
    elif [[ "$rt" == auto ]] && command -v getcap >/dev/null 2>&1 \
         && getcap "$gamescope_bin" 2>/dev/null | grep -q 'cap_sys_nice'; then
        extras+=(--rt)
    fi
    if [[ "$vrr" == 1 || ( "$vrr" == auto && "${MON_VRR:-0}" == 1 ) ]]; then
        extras+=(--adaptive-sync)
    fi
    in_w="${res%x*}"
    in_h="${res#*x}"
    out_w="${W:-1920}"
    out_h="${H:-1080}"
    filtro=()
    if [[ "$in_w" != "$out_w" || "$in_h" != "$out_h" ]]; then
        filtro=(-F fsr)
    fi
    # gamescope con cap_sys_nice (AT_SECURE=1) hace que ld.so borre LD_PRELOAD (Steam Overlay).
    # Con FSR_OVERLAY=1 se limpia antes de gamescope y se reinyecta tras «--» solo para el juego.
    if [[ "$overlay" == 1 && -n "${LD_PRELOAD:-}" ]]; then
        preload="$LD_PRELOAD"
        exec env -u LD_PRELOAD "$gamescope_bin" -w "$in_w" -h "$in_h" -W "$out_w" -H "$out_h" "${extras[@]}" \
            "${filtro[@]}" -f -- env "LD_PRELOAD=$preload" gamemoderun "$@"
    fi
    if [[ "$overlay" == 0 && -n "${LD_PRELOAD:-}" ]]; then
        exec env -u LD_PRELOAD "$gamescope_bin" -w "$in_w" -h "$in_h" -W "$out_w" -H "$out_h" "${extras[@]}" \
            "${filtro[@]}" -f -- gamemoderun "$@"
    fi
    exec "$gamescope_bin" -w "$in_w" -h "$in_h" -W "$out_w" -H "$out_h" "${extras[@]}" \
        "${filtro[@]}" -f -- gamemoderun "$@"
fi
echo "FSR no disponible: falta Gamescope. Se abre el juego sin reescalado, con GameMode." >&2
cmd=("$@")
if [[ "$hud" == 1 ]] && command -v mangohud >/dev/null 2>&1; then
    cmd=(mangohud "${cmd[@]}")
fi
if [[ "$overlay" == 0 ]]; then
    exec env -u LD_PRELOAD gamemoderun "${cmd[@]}"
fi
exec gamemoderun "${cmd[@]}"
