#!/usr/bin/env bash
# Lo llama gamemode (~/.config/gamemode.ini) y escritorio.lua al empezar y al terminar un juego.
#   inicio [origen]  → perfil de energía «performance», GPU a reloj máximo (vía juego-potencia o fallback),
#                      split_lock_mitigate=0 (si no lo gestiona sysctl), inhibición de inactividad (hypridle),
#                      prioridad CPU/IO en juegos sin gamemoderun, Syncthing y Spotify congelados,
#                      EasyEffects en bypass y pregunta no bloqueante sobre WhatsApp (ZapZap)
#   fin [origen]     → restaura todo (o ahorro de energía si sigues con batería)
#   descongelar      → devuelve las apps y servicios congelados sin salir del juego
#   priorizar        → aplica renice/ionice a las ventanas de juego activas detectadas por Hyprland
#   diagnostico      → informe completo del rendimiento en juegos (--resumen: una línea)
umask 077
run="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}"
estado="$run/juego-energia.perfil"
congeladas="$run/juego-congeladas"
pids_pausados="$run/juego-pids-pausados"
inhibidor="$run/juego-inhibidor.pid"
pregunta="$run/juego-pregunta"
split_lock_estado="$run/juego-energia.split_lock"
potencia_estado="${JUEGO_POTENCIA_ESTADO:-/run/juego-potencia.estado}"
power_supply_dir="${POWER_SUPPLY_DIR:-/sys/class/power_supply}"
orion_modo_env="${ORION_MODO_JUEGO_ENV:-${XDG_CONFIG_HOME:-$HOME/.config}/orion/modo-juego.env}"
gpu=""
for d in /sys/class/drm/card[0-9]*; do
    [ -e "$d/device/power_dpm_force_performance_level" ] && { gpu="${d##*card}"; break; }
done

leer_kv() {  # leer_kv ARCHIVO CLAVE
    [ -r "$1" ] || return 1
    awk -F= -v k="$2" '$1 == k { print substr($0, length(k) + 2); exit }' "$1"
}

frec_activa() {  # frec_activa ARCHIVO_PP_DPM
    [ -r "$1" ] || { echo "n/d"; return; }
    awk '/\*/ { print $2; exit }' "$1"
}

diagnostico() {
    local modo="${1:-completo}"
    local perfil plataforma drv gov epp boost
    local gpu_nivel sclk mclk fclk ppfeature
    local pot_estado="no instalado" pot_accion="" pot_temp="" pot_corte="" pot_ryzen="" pot_gpu="" pot_scx=""
    local scx_info="inactivo" mh_estado="no instalado"
    local gm_svc="inactivo" gm_grp="no"
    local ds="n/d" tear="n/d" vrr="n/d"
    local split_lock="n/d" max_map="n/d" ntsync="ausente"
    local gs="no instalado" gs_cap="no"
    local faltan=()

    perfil=$(powerprofilesctl get 2>/dev/null || echo "n/d")
    plataforma=$(cat /sys/firmware/acpi/platform_profile 2>/dev/null || echo "n/d")
    drv=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_driver 2>/dev/null || echo "n/d")
    gov=$(cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor 2>/dev/null || echo "n/d")
    epp=$(cat /sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference 2>/dev/null || echo "n/d")
    boost=$(cat /sys/devices/system/cpu/cpufreq/boost 2>/dev/null || echo "n/d")

    if [ -n "$gpu" ]; then
        local gdev="/sys/class/drm/card$gpu/device"
        gpu_nivel=$(cat "$gdev/power_dpm_force_performance_level" 2>/dev/null || echo "n/d")
        sclk=$(frec_activa "$gdev/pp_dpm_sclk")
        mclk=$(frec_activa "$gdev/pp_dpm_mclk")
        fclk=$(frec_activa "$gdev/pp_dpm_fclk")
        ppfeature=$(cat /sys/module/amdgpu/parameters/ppfeaturemask 2>/dev/null || echo "n/d")
    else
        gpu_nivel="n/d"; sclk="n/d"; mclk="n/d"; fclk="n/d"; ppfeature="n/d"
    fi

    if [ -r "$potencia_estado" ]; then
        pot_accion=$(leer_kv "$potencia_estado" accion)
        pot_temp=$(leer_kv "$potencia_estado" temperatura)
        pot_corte=$(leer_kv "$potencia_estado" corte_por_calor)
        pot_ryzen=$(leer_kv "$potencia_estado" ryzenadj)
        pot_gpu=$(leer_kv "$potencia_estado" gpu_gestionada)
        pot_scx=$(leer_kv "$potencia_estado" scx_modo)
        pot_estado="activo (${pot_accion:-?}, ${pot_temp:-?}°C, corte=${pot_corte:-?}, ryzenadj=${pot_ryzen:-?}, gpu=${pot_gpu:-?}${pot_scx:+, scx=$pot_scx})"
    elif systemctl list-unit-files juego-potencia.service >/dev/null 2>&1 \
         && [ "$(systemctl is-active juego-potencia.service 2>/dev/null)" = active ]; then
        pot_estado="activo (sin archivo de estado)"
    else
        faltan+=("servicio juego-potencia")
    fi

    if grep -qx 'ProtectHome=yes' /etc/systemd/system/juego-potencia.service 2>/dev/null; then
        pot_estado="$pot_estado [ProtectHome=yes]"
        faltan+=("juego-potencia.service desactualizado (ProtectHome=yes)")
    fi

    if [ "$modo" = "--resumen" ]; then
        ds=$(hyprctl getoption render:direct_scanout 2>/dev/null | awk '/^int:/ { print $2; exit }')
        printf 'perfil=%s · gpu=%s · direct_scanout=%s · juego-potencia=%s\n' \
            "$perfil" "$gpu_nivel" "${ds:-n/d}" "$pot_estado"
        return 0
    fi

    if [ -n "$gpu" ] && [ -r /sys/module/amdgpu/parameters/ppfeaturemask ] && [ "$ppfeature" != "0xffffffff" ]; then
        faltan+=("amdgpu.ppfeaturemask=0xffffffff")
    fi

    if command -v scxctl >/dev/null 2>&1 && scx_info=$(timeout 2 scxctl get 2>/dev/null) && [ -n "$scx_info" ]; then
        :
    elif [ -r /sys/kernel/sched_ext/root/ops ]; then
        scx_info=$(cat /sys/kernel/sched_ext/root/ops 2>/dev/null || echo "activo")
    else
        scx_info="inactivo"
    fi

    if command -v mangohud >/dev/null 2>&1; then
        mh_estado="instalado"
    fi

    if systemctl --user is-active --quiet gamemoded.service 2>/dev/null; then gm_svc="activo"; fi
    if id -nG | grep -qw gamemode; then gm_grp="sí"; else faltan+=("usuario en grupo gamemode"); fi

    if command -v hyprctl >/dev/null 2>&1; then
        ds=$(hyprctl getoption render:direct_scanout 2>/dev/null | awk '/^int:/ { print $2; exit }')
        tear=$(hyprctl getoption general:allow_tearing 2>/dev/null | awk '/^bool:/ { print $2; exit }')
        vrr=$(hyprctl getoption misc:vrr 2>/dev/null | awk '/^int:/ { print $2; exit }')
    fi

    split_lock=$(cat /proc/sys/kernel/split_lock_mitigate 2>/dev/null || echo "n/d")
    [ "$split_lock" = "0" ] || faltan+=("kernel.split_lock_mitigate=0")
    max_map=$(cat /proc/sys/vm/max_map_count 2>/dev/null || echo "n/d")
    if [ -e /dev/ntsync ]; then ntsync="disponible"; else faltan+=("módulo ntsync"); fi

    if command -v gamescope >/dev/null 2>&1; then
        gs=$(command -v gamescope)
        if command -v getcap >/dev/null 2>&1 && getcap "$gs" 2>/dev/null | grep -q 'cap_sys_nice'; then
            gs_cap="sí"
        else
            faltan+=("cap_sys_nice en gamescope")
        fi
    else
        faltan+=("gamescope")
    fi

    echo "DIAGNÓSTICO DE RENDIMIENTO EN JUEGOS"
    echo "Energía:       perfil=$perfil · plataforma=$plataforma"
    echo "CPU:           driver=$drv · governor=$gov · epp=$epp · boost=$boost"
    echo "GPU (card${gpu:-?}):   nivel=$gpu_nivel · sclk=$sclk · mclk=$mclk · fclk=$fclk · ppfeaturemask=$ppfeature"
    echo "juego-potencia: $pot_estado"
    echo "sched-ext:     $scx_info"
    echo "GameMode:      servicio=$gm_svc · grupo gamemode=$gm_grp"
    echo "Hyprland:      direct_scanout=${ds:-n/d} · allow_tearing=${tear:-n/d} · vrr=${vrr:-n/d}"
    echo "Kernel:        split_lock_mitigate=$split_lock · vm.max_map_count=$max_map · ntsync=$ntsync"
    echo "Gamescope:     $gs · cap_sys_nice=$gs_cap · mangohud=$mh_estado"
    if (( ${#faltan[@]} > 0 )); then
        echo
        echo "Ajustes de sistema pendientes: ${faltan[*]}"
        echo "Aplícalos con:  ~/dotfiles/potencia/instalar.sh && ~/dotfiles/instalar/optimizar-sistema.sh"
    else
        echo
        echo "Todos los ajustes de sistema están activos."
    fi
}

if [ "${1:-}" = diagnostico ]; then
    diagnostico "${2:-completo}"
    exit 0
fi

[ -d "$run" ] && [ -w "$run" ] || { echo "No hay directorio de sesión disponible" >&2; exit 1; }
origen="${2:-gamemode}"
case "$origen" in gamemode|escritorio) ;; *) echo "Origen de juego desconocido" >&2; exit 2 ;; esac
exec 9>"$run/juego-energia.lock"
flock -w 8 9 || exit 1

potencia_gestiona_gpu() {
    [ -r "$potencia_estado" ] && grep -qx 'gpu_gestionada=1' "$potencia_estado" 2>/dev/null || return 1
    if [ -n "${JUEGO_POTENCIA_ESTADO:-}" ]; then return 0; fi
    # Si el servicio instalado tiene ProtectHome=yes, systemd oculta /run/user y nunca verá juego-activo.
    if grep -qx 'ProtectHome=yes' /etc/systemd/system/juego-potencia.service 2>/dev/null; then return 1; fi
    systemctl is-active --quiet juego-potencia.service 2>/dev/null && return 0
    local mtime ahora
    mtime=$(stat -c %Y "$potencia_estado" 2>/dev/null) || return 1
    ahora=$(date +%s)
    (( ahora - mtime <= 15 ))
}
gpu_nivel() {  # sin el grupo, pkexec pediría contraseña en mitad del juego: mejor no tocar
    [ -n "$gpu" ] && id -nG | grep -qw gamemode && timeout 2 pkexec /usr/lib/gamemode/gpuclockctl "$gpu" set "$1" >/dev/null 2>&1
}
gpu_inicio() {
    [ -n "$gpu" ] || return 0
    if potencia_gestiona_gpu; then return 0; fi
    local previo
    previo=$(cat "/sys/class/drm/card$gpu/device/power_dpm_force_performance_level" 2>/dev/null)
    case "$previo" in
        auto|low|high|profile_standard|profile_min_sclk|profile_min_mclk|profile_peak)
            if gpu_nivel high; then printf '%s %s\n' "$gpu" "$previo" > "$run/juego-energia.gpu"; fi ;;
    esac
}
gpu_fin() {
    if potencia_gestiona_gpu; then
        rm -f "$run/juego-energia.gpu"
        return 0
    fi
    local dispositivo previo
    if [ -r "$run/juego-energia.gpu" ] && read -r dispositivo previo < "$run/juego-energia.gpu"; then
        # Si cambió la numeración del dispositivo no se modifica otra tarjeta.
        if [ "$dispositivo" = "$gpu" ]; then gpu_nivel "$previo"; fi
        rm -f "$run/juego-energia.gpu"
    fi
}
split_lock_inicio() {
    if potencia_gestiona_gpu; then return 0; fi
    [ -r /proc/sys/kernel/split_lock_mitigate ] || return 0
    id -nG | grep -qw gamemode && [ -x /usr/lib/gamemode/procsysctl ] || return 0
    local previo
    previo=$(cat /proc/sys/kernel/split_lock_mitigate 2>/dev/null)
    if [ "$previo" = "1" ]; then
        if timeout 2 pkexec /usr/lib/gamemode/procsysctl split_lock_mitigate 0 >/dev/null 2>&1; then
            printf '%s\n' "$previo" > "$split_lock_estado"
        fi
    fi
}
split_lock_fin() {
    local previo
    if [ -r "$split_lock_estado" ] && read -r previo < "$split_lock_estado"; then
        if id -nG | grep -qw gamemode && [ -x /usr/lib/gamemode/procsysctl ]; then
            timeout 2 pkexec /usr/lib/gamemode/procsysctl split_lock_mitigate "$previo" >/dev/null 2>&1
        fi
        rm -f "$split_lock_estado"
    fi
}
con_bateria() {
    local hay_mains=0 d
    for d in "$power_supply_dir"/*; do
        [ -r "$d/type" ] && [ "$(cat "$d/type" 2>/dev/null)" = Mains ] || continue
        hay_mains=1
        [ "$(cat "$d/online" 2>/dev/null)" = 1 ] && return 1
    done
    (( hay_mains == 1 ))
}
inhibir_inicio() {
    command -v systemd-inhibit >/dev/null 2>&1 || return 0
    inhibir_fin
    systemd-inhibit --what=idle --who="Modo juego" --why="Juego activo" --mode=block \
        sleep infinity 9>&- </dev/null >/dev/null 2>&1 &
    printf '%s\n' "$!" > "$inhibidor"
}
inhibir_fin() {
    local pid
    if [ -r "$inhibidor" ] && read -r pid < "$inhibidor" && [[ $pid =~ ^[0-9]+$ ]]; then
        kill "$pid" 2>/dev/null
    fi
    rm -f "$inhibidor"
}
priorizar_juegos() {
    local hypr_estado="$run/hypr-escritorio-${HYPRLAND_INSTANCE_SIGNATURE:-}.state"
    local ventanas pids pid
    [ -r "$hypr_estado" ] || return 0
    ventanas=$(leer_kv "$hypr_estado" juego_ventanas)
    [ -n "$ventanas" ] || return 0
    command -v hyprctl >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1 || return 0
    pids=$(hyprctl -j clients 2>/dev/null | python3 -c '
import json, sys
addrs = {a for a in sys.argv[1].split(",") if a}
vistos = set()
for w in json.load(sys.stdin):
    addr = str(w.get("address", ""))
    pid = w.get("pid")
    if addr in addrs and isinstance(pid, int) and pid > 0 and pid not in vistos:
        vistos.add(pid)
        print(pid)
' "$ventanas" 2>/dev/null) || return 0
    for pid in $pids; do
        command -v ionice >/dev/null 2>&1 && ionice -c 2 -n 0 -p "$pid" >/dev/null 2>&1
        command -v renice >/dev/null 2>&1 && renice -n -10 -p "$pid" >/dev/null 2>&1
    done
}
scopes() {  # cada app flatpak vive en su scope de systemd: congelarlo para todos sus procesos a la vez
    systemctl --user list-units --type=scope --state=running --no-legend --plain "$@" 2>/dev/null |
        while read -r u _; do echo "$u"; done
}
congelar() {  # $@ = unidades (scopes o services)
    local u
    for u in "$@"; do systemctl --user freeze "$u" 2>/dev/null && echo "$u" >> "$congeladas"; done
}
congelar_spotify() {  # si estás escuchando música, se respeta
    [ "$(leer_kv "$orion_modo_env" AUTO_CONGELAR_SPOTIFY || echo 1)" = "0" ] && return 0
    mapfile -t s < <(scopes 'app-flatpak-com.spotify.Client-*')
    [ "${#s[@]}" -gt 0 ] || return 0
    [ "$(timeout 2 playerctl -p spotify status 2>/dev/null)" = Playing ] && return 0
    congelar "${s[@]}"
}
congelar_syncthing() {
    [ "$(leer_kv "$orion_modo_env" AUTO_CONGELAR_SYNCTHING || echo 1)" = "0" ] && return 0
    if systemctl --user is-active --quiet syncthing.service 2>/dev/null; then
        congelar syncthing.service
    fi
}
congelar_navegadores() {  # opcional (AUTO_CONGELAR_NAVEGADORES=1); respeta si hay audio en reproducción
    [ "$(leer_kv "$orion_modo_env" AUTO_CONGELAR_NAVEGADORES || echo 0)" = "1" ] || return 0
    local pids pid
    mapfile -t pids < <(pgrep -u "$(id -u)" -x 'opera|firefox' 2>/dev/null || true)
    [ "${#pids[@]}" -gt 0 ] || return 0
    [ "$(timeout 2 playerctl -p chromium,firefox,opera status 2>/dev/null)" = Playing ] && return 0
    for pid in "${pids[@]}"; do
        [[ $pid =~ ^[0-9]+$ ]] || continue
        if kill -STOP "$pid" 2>/dev/null; then
            echo "$pid" >> "$pids_pausados"
        fi
    done
}
preguntar_whatsapp() {  # en segundo plano: el juego arranca sin esperar la respuesta
    local salida id accion pid i=0
    mapfile -t z < <(scopes 'app-flatpak-com.rtosta.zapzap-*')
    [ "${#z[@]}" -gt 0 ] && command -v notify-send >/dev/null || return 0
    salida=$(mktemp "$run/juego-pregunta.XXXXXX") || return 0
    pid=""
    cerrar_aviso() {
        id=$(head -n1 "$salida" 2>/dev/null)
        [[ $id =~ ^[0-9]+$ ]] && timeout 2 gdbus call --session --dest org.freedesktop.Notifications \
            --object-path /org/freedesktop/Notifications \
            --method org.freedesktop.Notifications.CloseNotification "$id" >/dev/null 2>&1
        [ -n "$pid" ] && kill "$pid" 2>/dev/null
    }
    trap 'cerrar_aviso; rm -f "$salida"; exit 0' TERM INT
    # Crítica: es la única que se muestra con el No molestar del modo juego (Notificaciones.qml)
    notify-send -p -u critical -a "Modo juego" -i com.rtosta.zapzap \
        -A pausar="Pausar" -A cerrar="Cerrar" -A dejar="Dejar abierto" \
        "¿Qué hago con WhatsApp mientras juegas?" \
        "Pausar libera procesador y memoria y vuelve tal cual al terminar. Si no eliges, se queda abierto." \
        > "$salida" 2>/dev/null &
    pid=$!
    while kill -0 "$pid" 2>/dev/null && [ $i -lt 90 ]; do sleep 0.5 & wait $!; i=$((i+1)); done
    kill -0 "$pid" 2>/dev/null && cerrar_aviso
    accion=$(sed -n 2p "$salida"); rm -f "$salida"
    exec 9>"$run/juego-energia.lock"; flock -w 8 9 || return 0
    [ -e "$run/juego-activo" ] || return 0          # el juego ya terminó: no se toca nada
    mapfile -t z < <(scopes 'app-flatpak-com.rtosta.zapzap-*')
    case "$accion" in
        pausar) congelar "${z[@]}" ;;
        cerrar) for u in "${z[@]}"; do systemctl --user stop "$u" 2>/dev/null; done ;;  # SIGTERM: cierre normal
    esac
}
cancelar_pregunta() {
    local pid
    [ -r "$pregunta" ] && read -r pid < "$pregunta" && [[ $pid =~ ^[0-9]+$ ]] && kill "$pid" 2>/dev/null
    rm -f "$pregunta"
}
quickshell_activo() {
    [ -d "$run/quickshell" ] && command -v qs >/dev/null 2>&1
}
descongelar() {
    local u pid
    [ -r "$congeladas" ] && while read -r u; do systemctl --user thaw "$u" 2>/dev/null; done < "$congeladas"
    rm -f "$congeladas"
    if [ -r "$pids_pausados" ]; then
        while read -r pid; do
            [[ $pid =~ ^[0-9]+$ ]] && kill -CONT "$pid" 2>/dev/null
        done < "$pids_pausados"
        rm -f "$pids_pausados"
    fi
}
easyeffects_bypass() {  # 1 = efectos apagados (el sonido sigue pasando), 2 = efectos otra vez
    if [ "$1" = "1" ] && [ "$(leer_kv "$orion_modo_env" AUTO_EASYEFFECTS_BYPASS || echo 1)" = "0" ]; then
        return 0
    fi
    pgrep -x easyeffects >/dev/null && timeout 3 easyeffects -b "$1" >/dev/null 2>&1
}
case "${1:-}" in
    inicio)
        touch "$run/juego-energia.$origen"
        if [ -e "$run/juego-activo" ]; then
            if [ "$origen" = escritorio ]; then
                priorizar_juegos
                if quickshell_activo; then
                    qs ipc call avisoJuego actualizar 9>&- </dev/null >/dev/null 2>&1 &
                fi
            fi
            exit 0
        fi
        previo=$(powerprofilesctl get 2>/dev/null)
        case "$previo" in performance|balanced|power-saver) printf '%s\n' "$previo" > "$estado" ;; esac
        powerprofilesctl set performance || echo "No se pudo activar el perfil de rendimiento" >&2
        touch "$run/juego-activo"
        inhibir_inicio
        gpu_inicio
        split_lock_inicio
        [ "$origen" = escritorio ] && priorizar_juegos
        congelar_syncthing
        congelar_spotify
        congelar_navegadores
        if quickshell_activo; then
            if [ "$(leer_kv "$orion_modo_env" AUTO_AVISO_JUEGO || echo 1)" != "0" ]; then
                qs ipc call avisoJuego mostrar 9>&- </dev/null >/dev/null 2>&1 &
            else
                qs ipc call osd mensaje "Modo Juego activo · PC optimizado" f0297 9>&- </dev/null >/dev/null 2>&1 &
            fi
        else
            cancelar_pregunta
            preguntar_whatsapp 9>&- </dev/null >/dev/null 2>&1 &
            echo $! > "$pregunta"
        fi
        easyeffects_bypass 1 ;;
    fin)
        rm -f "$run/juego-energia.$origen"
        # GameMode y el compositor pueden detectar el mismo juego. Se restaura al salir de ambos.
        if [ -e "$run/juego-energia.gamemode" ] || [ -e "$run/juego-energia.escritorio" ]; then exit 0; fi
        [ -e "$run/juego-activo" ] || exit 0
        previo=$(cat "$estado" 2>/dev/null); rm -f "$estado" "$run/juego-activo"
        if con_bateria; then previo=power-saver; fi
        powerprofilesctl set "${previo:-balanced}"
        inhibir_fin
        gpu_fin
        split_lock_fin
        cancelar_pregunta
        descongelar
        easyeffects_bypass 2
        if quickshell_activo; then
            qs ipc call avisoJuego ocultar 9>&- </dev/null >/dev/null 2>&1 &
            qs ipc call osd mensaje "Modo Juego desactivado · PC normal" f0297 9>&- </dev/null >/dev/null 2>&1 &
        fi ;;
    descongelar) descongelar ;;
    priorizar)   priorizar_juegos ;;
    *) echo "uso: $0 inicio|fin|descongelar|priorizar|diagnostico [--resumen]" >&2; exit 2 ;;
esac
exit 0
