#!/usr/bin/env bash
# Instala y configura todo lo de rendimiento en juegos que necesita root:
#   1. Paquetes (gamescope, gamemode, lib32-gamemode, vulkan-radeon, lib32-vulkan-radeon, mangohud, lib32-mangohud, ryzenadj opcional)
#   2. Usuario en el grupo «gamemode» (renice, gpuclockctl y procsysctl sin contraseña)
#   3. Módulo ntsync (sincronización NT nativa en kernel 6.18+ para Proton/Wine)
#   4. Ajustes sysctl de baja latencia en /etc/sysctl.d/99-juego-rendimiento.conf (sin tocar 99-vm-zram.conf)
#   5. Capacidad cap_sys_nice en /usr/bin/gamescope (para --rt)
#   6. Comprobación de ryzenadj (fallback opcional a ryzen_smu-dkms-git)
#   7. Servicio juego-potencia (TDP Ryzen + GPU DPM amdgpu: solo jugando, con cargador y sin calor excesivo)
#   8. Diagnóstico final de toda la pila
#
# Uso (como tu usuario, NO con sudo; pedirá la contraseña):
#   ~/dotfiles/potencia/instalar.sh
#   ~/dotfiles/potencia/instalar.sh --simular
#   ~/dotfiles/potencia/instalar.sh --quitar
set -uo pipefail
[[ $EUID -ne 0 ]] || { echo "Ejecútalo sin sudo (yay no funciona como root); ya pedirá la contraseña."; exit 1; }
cd "$(dirname "$(readlink -f "$0")")"

SIMULAR=0
QUITAR=0
case "${1:-}" in
    "")        ;;
    --simular) SIMULAR=1 ;;
    --quitar)  QUITAR=1 ;;
    *) echo "uso: $0 [--simular|--quitar]" >&2; exit 2 ;;
esac

run() {
    if (( SIMULAR == 1 )); then
        printf '  [simular] %s\n' "$*"
        return 0
    fi
    "$@"
}

escribir_root() {  # escribir_root RUTA  (contenido por stdin)
    local destino=$1 tmp
    tmp=$(mktemp)
    cat > "$tmp"
    if cmp -s "$tmp" "$destino" 2>/dev/null; then
        echo "  ✓ $destino ya estaba al día"
        rm -f "$tmp"
        return 0
    fi
    if (( SIMULAR == 1 )); then
        printf '  [simular] escribir %s:\n' "$destino"
        sed 's/^/      /' "$tmp"
        rm -f "$tmp"
        return 0
    fi
    sudo install -Dm644 "$tmp" "$destino" && rm -f "$tmp" && echo "  ✓ escrito $destino"
}

if (( QUITAR == 1 )); then
    sudo systemctl disable --now juego-potencia.service 2>/dev/null || true
    sudo rm -f /etc/systemd/system/juego-potencia.service /usr/local/bin/juego-potencia
    sudo rm -f /etc/modules-load.d/ntsync.conf /etc/sysctl.d/99-juego-rendimiento.conf
    sudo systemctl daemon-reload
    sudo sysctl --system >/dev/null 2>&1 || true
    echo "✓ juego-potencia, ntsync.conf y 99-juego-rendimiento.conf quitados"
    echo "  (Si también quieres revertir grupo/setcap: sudo gpasswd -d $USER gamemode; sudo setcap -r /usr/bin/gamescope)"
    exit 0
fi

es_mendocino() {
    grep -qE '^cpu family[[:space:]]*:[[:space:]]*23$' /proc/cpuinfo 2>/dev/null \
        && grep -qE '^model[[:space:]]*:[[:space:]]*160$' /proc/cpuinfo 2>/dev/null
}

echo "── 1. Paquetes de juegos y Vulkan"
PAQ=(gamescope gamemode lib32-gamemode vulkan-radeon lib32-vulkan-radeon mangohud lib32-mangohud)
run sudo pacman -S --needed --noconfirm "${PAQ[@]}" || exit 1
if es_mendocino; then
    echo "  ✓ CPU Mendocino detectada (ryzenadj/ryzen_smu no soportados): se omite ryzenadj"
elif command -v yay >/dev/null 2>&1; then
    run yay -S --needed --noconfirm ryzenadj || echo "  ! No se pudo instalar ryzenadj (se instalará igual juego-potencia para GPU DPM)"
elif ! command -v ryzenadj >/dev/null 2>&1; then
    echo "  ! Falta yay y ryzenadj no está instalado (se instalará igual juego-potencia para GPU DPM)"
fi

echo "── 2. Grupo gamemode"
if id -nG "$USER" | grep -qw gamemode; then
    echo "  ✓ $USER ya pertenece al grupo gamemode"
else
    run sudo usermod -aG gamemode "$USER" || exit 1
    echo "  ! Cierra e inicia sesión una vez para que el grupo gamemode surta efecto en tu sesión actual"
fi

echo "── 3. Módulo ntsync (Proton/Wine)"
escribir_root /etc/modules-load.d/ntsync.conf <<'EOF'
ntsync
EOF
if [ -e /dev/ntsync ]; then
    echo "  ✓ /dev/ntsync ya está disponible"
else
    run sudo modprobe ntsync || echo "  ! No se pudo cargar ntsync en este kernel"
fi

echo "── 4. Ajustes sysctl para juegos (sin tocar 99-vm-zram.conf)"
escribir_root /etc/sysctl.d/99-juego-rendimiento.conf <<'EOF'
# Baja latencia y estabilidad de frametimes en juegos (Proton/Wine/nativos).
# Gestionado desde ~/dotfiles/potencia/instalar.sh — no modifica 99-vm-zram.conf.
kernel.split_lock_mitigate = 0
vm.max_map_count = 2147483642
vm.dirty_bytes = 268435456
vm.dirty_background_bytes = 67108864
vm.compaction_proactiveness = 0
kernel.nmi_watchdog = 0
EOF
run sudo sysctl --system >/dev/null

echo "── 5. Capacidad RT en gamescope (cap_sys_nice)"
GS_BIN=$(command -v gamescope 2>/dev/null || echo /usr/bin/gamescope)
if [ -x "$GS_BIN" ]; then
    if command -v getcap >/dev/null 2>&1 && getcap "$GS_BIN" 2>/dev/null | grep -q 'cap_sys_nice'; then
        echo "  ✓ $GS_BIN ya tiene cap_sys_nice"
    else
        run sudo setcap 'cap_sys_nice=eip' "$GS_BIN" || echo "  ! No se pudo aplicar cap_sys_nice a $GS_BIN"
    fi
else
    echo "  ! No se encontró $GS_BIN"
fi

echo "── 6. Comprobación de ryzenadj"
if es_mendocino; then
    echo "  ✓ CPU Mendocino (family 23, model 160): juego-potencia gestionará GPU DPM y scx_lavd en modo Gaming."
elif (( SIMULAR == 1 )); then
    echo "  [simular] comprobar sudo ryzenadj -i (y fallback opcional a ryzen_smu-dkms-git)"
elif command -v ryzenadj >/dev/null 2>&1; then
    lee() { sudo ryzenadj -i 2>/dev/null | grep -q 'STAPM LIMIT'; }
    if ! lee; then
        echo "   No directamente: intento instalar el módulo ryzen_smu y volver a probar"
        if command -v yay >/dev/null 2>&1 && yay -S --needed --noconfirm ryzen_smu-dkms-git; then
            sudo modprobe ryzen_smu && echo ryzen_smu | sudo tee /etc/modules-load.d/ryzen_smu.conf >/dev/null
        fi
    fi
    if lee; then
        sudo ryzenadj -i | grep -E 'STAPM LIMIT|PPT LIMIT (FAST|SLOW)|THM LIMIT CORE'
    else
        echo "  ! ryzenadj no puede leer los límites de este procesador; juego-potencia gestionará solo GPU DPM."
    fi
else
    echo "  ! ryzenadj no disponible; juego-potencia gestionará solo GPU DPM."
fi

echo "── 7. Servicio juego-potencia"
run sudo install -Dm755 juego-potencia /usr/local/bin/juego-potencia
run sudo install -Dm644 juego-potencia.service /etc/systemd/system/juego-potencia.service
run sudo systemctl daemon-reload
run sudo systemctl enable --now juego-potencia.service
if (( SIMULAR == 0 )); then
    sudo systemctl restart juego-potencia.service
    sleep 3
    systemctl --no-pager --lines=5 status juego-potencia.service | sed -n '1,3p;/Límites/p;/GPU DPM/p'
    echo
    juego-potencia estado
fi

echo "── 8. Diagnóstico"
if (( SIMULAR == 0 )); then
    "$HOME/.config/hypr/scripts/juego-energia.sh" diagnostico
else
    echo "  [simular] ~/.config/hypr/scripts/juego-energia.sh diagnostico"
fi
echo "✓ Listo. Ver qué hace mientras juegas:  juego-potencia estado   ·   journalctl -u juego-potencia -f"
