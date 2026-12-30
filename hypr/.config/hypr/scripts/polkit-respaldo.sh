#!/usr/bin/env bash
# Respaldo del agente de polkit (la ventana de la contraseña de administrador).
# El agente normal lo dibuja Quickshell (Autorizacion.qml). Solo puede haber uno por sesión,
# así que hyprpolkitagent ya no arranca de entrada: este script lo lanza si Quickshell no tiene
# el suyo registrado (no cargó, se cayó…), para no quedarse nunca sin forma de autorizar.
#   polkit-respaldo.sh          espera a Quickshell al iniciar y luego vigila con backoff
#   polkit-respaldo.sh estado   dice quién atiende ahora las peticiones

registrado() {
    local out intentos=1
    pgrep -x qs >/dev/null 2>&1 && intentos=3
    for i in $(seq "$intentos"); do
        out=$(LC_ALL=C.UTF-8 timeout 5 qs ipc call polkit registrado 2>/dev/null | tail -n1 | tr -d '[:space:]')
        [ "$out" = "si" ] && return 0
        [ "$i" -lt "$intentos" ] && sleep 2
    done
    return 1
}

respaldo_activo() { systemctl --user is-active --quiet hyprpolkitagent; }

agente_duplicado_reciente() {
    journalctl --user -u hyprpolkitagent --since "5 minutes ago" --no-pager -o cat 2>/dev/null \
        | grep -q "An authentication agent already exists"
}

if [ "${1:-}" = "estado" ]; then
    if registrado; then echo "quickshell"
    elif respaldo_activo; then echo "hyprpolkitagent"
    else echo "ninguno"; fi
    exit 0
fi

# Evitar instancias duplicadas del vigilante
exec 9>"${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/orion-polkit-respaldo.lock"
flock -n 9 || exit 0

# Al iniciar: hasta 20 s para que Quickshell cargue y registre su agente
for _ in $(seq 20); do
    registrado && break
    sleep 1
done

espera=60
while :; do
    if registrado || respaldo_activo; then
        espera=60
    else
        # Segunda comprobación para no reaccionar a una recarga QML momentánea
        sleep 2
        if registrado || respaldo_activo; then
            espera=60
        elif agente_duplicado_reciente; then
            # Ya existe otro agente registrado en polkitd: evita reiniciar en bucle y generar coredumps
            espera=$(( espera * 2 ))
            [ "$espera" -gt 600 ] && espera=600
        else
            systemctl --user reset-failed hyprpolkitagent 2>/dev/null || true
            if systemctl --user start hyprpolkitagent 2>/dev/null; then
                espera=60
            else
                espera=$(( espera * 2 ))
                [ "$espera" -gt 600 ] && espera=600
            fi
        fi
    fi
    sleep "$espera"
done
