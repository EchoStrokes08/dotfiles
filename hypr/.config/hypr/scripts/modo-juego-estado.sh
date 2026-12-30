#!/usr/bin/env bash
# Estado explícito del coordinador; un perfil sin animaciones no equivale a modo juego.
estado="${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/hypr-escritorio-${HYPRLAND_INSTANCE_SIGNATURE:-}.state"
potencia_estado="${JUEGO_POTENCIA_ESTADO:-/run/juego-potencia.estado}"
if rg -q '^juego_activo=true$' "$estado" 2>/dev/null; then
    perfil=$(powerprofilesctl get 2>/dev/null || echo "n/d")
    gpu_nivel="n/d"
    for d in /sys/class/drm/card[0-9]*; do
        if [ -r "$d/device/power_dpm_force_performance_level" ]; then
            gpu_nivel=$(cat "$d/device/power_dpm_force_performance_level" 2>/dev/null || echo "n/d")
            break
        fi
    done
    extra="Energía: $perfil · GPU: $gpu_nivel"
    if [ -r "$potencia_estado" ]; then
        accion=$(awk -F= '$1=="accion"{print $2; exit}' "$potencia_estado")
        temp=$(awk -F= '$1=="temperatura"{print $2; exit}' "$potencia_estado")
        corte=$(awk -F= '$1=="corte_por_calor"{print $2; exit}' "$potencia_estado")
        [ -n "$accion" ] && extra="$extra · Potencia: $accion"
        [ -n "$temp" ] && extra="$extra (${temp}°C)"
        [ "$corte" = "1" ] && extra="$extra [corte térmico]"
    fi
    # Escapar caracteres especiales para JSON válido
    extra=${extra//\\/\\\\}
    extra=${extra//\"/\\\"}
    extra=${extra//$'\n'/ }
    printf '{"text":"󰊗","class":"activo","tooltip":"Modo juego ACTIVO · %s · clic para desactivar"}\n' "$extra"
else
    echo '{"text":"󰊗","class":"inactivo","tooltip":"Modo juego apagado · clic para activar (o SUPER+SHIFT+G)"}'
fi
