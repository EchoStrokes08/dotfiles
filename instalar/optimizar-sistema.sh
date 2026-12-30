#!/usr/bin/env bash
# optimizar-sistema.sh: optimizaciones de nivel sistema raíz para ORION (Arch Linux · Ryzen 5 7520U · Radeon 610M).
# Idempotente: puedes ejecutarlo varias veces; solo toca lo que aún no esté configurado.
#
#   ~/dotfiles/instalar/optimizar-sistema.sh --simular   muestra cada cambio sin tocar nada
#   ~/dotfiles/instalar/optimizar-sistema.sh             aplica ajustes de rendimiento/estabilidad (sin borrar paquetes)
#   ~/dotfiles/instalar/optimizar-sistema.sh --limpiar   aplica ajustes + limpieza quirúrgica de paquetes/caché/coredumps
set -uo pipefail

SIMULAR=0; LIMPIAR=0
for arg in "$@"; do
    case "$arg" in
        --simular) SIMULAR=1 ;;
        --limpiar) LIMPIAR=1 ;;
        -h|--help)
            sed -n '2,8p' "$0" | sed 's/^# \{0,1\}//'
            exit 0 ;;
        *) echo "Opción desconocida: $arg (usa --simular o --limpiar)" >&2; exit 2 ;;
    esac
done

B=$'\e[1m'; NAR=$'\e[38;2;245;158;45m'; VER=$'\e[38;2;169;207;84m'; AMA=$'\e[38;2;236;197;79m'; ROJ=$'\e[38;2;255;85;92m'; R=$'\e[0m'
paso()  { printf '\n%s==> %s%s\n' "$NAR$B" "$*" "$R"; }
ok()    { printf '%s  ✓ %s%s\n' "$VER" "$*" "$R"; }
aviso() { printf '%s  ! %s%s\n' "$AMA" "$*" "$R"; }
err()   { printf '%s  ✗ %s%s\n' "$ROJ" "$*" "$R"; }
run()   { if [ "$SIMULAR" = 1 ]; then printf '  %s[simular]%s %s\n' "$B" "$R" "$*"; return 0; fi; "$@"; }

escribir() {  # escribir RUTA (contenido por stdin)
    local dst=$1 tmp; tmp=$(mktemp); cat > "$tmp"
    if cmp -s "$tmp" "$dst" 2>/dev/null; then ok "$dst ya estaba bien"; rm -f "$tmp"; return 0; fi
    if [ "$SIMULAR" = 1 ]; then
        printf '  %s[simular]%s escribir %s:\n' "$B" "$R" "$dst"
        sed 's/^/      /' "$tmp"; rm -f "$tmp"; return 0
    fi
    sudo install -Dm644 "$tmp" "$dst" && rm -f "$tmp" && ok "escrito $dst"
}

[ "$EUID" -ne 0 ] || { err "Ejecútalo SIN sudo (lo pedirá cuando haga falta)."; exit 1; }
[ "$SIMULAR" = 1 ] || sudo -v || exit 1

FS_RAIZ=$(findmnt -no FSTYPE / 2>/dev/null || echo "ext4")

# ── 1. Locale completo ──────────────────────────────────────────────────
paso "1. Locale completo (es_CO, es_MX y en_US UTF-8)"
LOC_CAMBIO=0
for loc in "es_CO.UTF-8 UTF-8" "es_MX.UTF-8 UTF-8" "en_US.UTF-8 UTF-8"; do
    esc=${loc//./\\.}
    if grep -qE "^${esc}[[:space:]]*$" /etc/locale.gen 2>/dev/null; then
        ok "$loc ya habilitado"
    elif grep -qE "^#[[:space:]]*${esc}" /etc/locale.gen 2>/dev/null; then
        run sudo sed -i -E "s|^#[[:space:]]*(${esc}.*)|\1|" /etc/locale.gen
        LOC_CAMBIO=1
    else
        aviso "$loc no encontrado en /etc/locale.gen"
    fi
done
if [ "$LOC_CAMBIO" = 1 ]; then
    run sudo locale-gen && ok "locale-gen completado"
fi

# ── 2. Arranque ultrarrápido ────────────────────────────────────────────
paso "2. Arranque ultrarrápido (sin esperar red en Ollama ni initrd pesado)"
escribir /etc/systemd/system/ollama.service.d/sin-esperar-red.conf <<'EOF'
# Ollama escucha en localhost: no necesita retrasar el arranque esperando red.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Unit]
Wants=
After=local-fs.target
EOF
if systemctl is-enabled --quiet NetworkManager-wait-online.service 2>/dev/null; then
    run sudo systemctl disable NetworkManager-wait-online.service && ok "NetworkManager-wait-online.service deshabilitado (~4 s menos)"
else
    ok "NetworkManager-wait-online.service ya deshabilitado"
fi
run sudo systemctl daemon-reload

if [ -r /etc/mkinitcpio.conf ]; then
    MK_CAMBIO=0
    if ! grep -qE '^MODULES=\(.*amdgpu.*nvme.*\)' /etc/mkinitcpio.conf; then
        run sudo sed -i -E 's|^MODULES=\(.*\)|MODULES=(amdgpu nvme)|' /etc/mkinitcpio.conf
        MK_CAMBIO=1
    fi
    if ! grep -qE '^COMPRESSION="zstd"$' /etc/mkinitcpio.conf; then
        if grep -qE '^#?COMPRESSION=' /etc/mkinitcpio.conf; then
            run sudo sed -i -E 's|^#?COMPRESSION=.*|COMPRESSION="zstd"|' /etc/mkinitcpio.conf
        else
            [ "$SIMULAR" = 1 ] && echo "  [simular] añadir COMPRESSION=\"zstd\" a /etc/mkinitcpio.conf" || printf '\nCOMPRESSION="zstd"\n' | sudo tee -a /etc/mkinitcpio.conf >/dev/null
        fi
        MK_CAMBIO=1
    fi
    if ! grep -qE '^COMPRESSION_OPTIONS=\(-3 -T0\)$' /etc/mkinitcpio.conf; then
        if grep -qE '^#?COMPRESSION_OPTIONS=' /etc/mkinitcpio.conf; then
            run sudo sed -i -E 's|^#?COMPRESSION_OPTIONS=.*|COMPRESSION_OPTIONS=(-3 -T0)|' /etc/mkinitcpio.conf
        else
            [ "$SIMULAR" = 1 ] && echo "  [simular] añadir COMPRESSION_OPTIONS=(-3 -T0) a /etc/mkinitcpio.conf" || printf 'COMPRESSION_OPTIONS=(-3 -T0)\n' | sudo tee -a /etc/mkinitcpio.conf >/dev/null
        fi
        MK_CAMBIO=1
    fi
    if [ "$MK_CAMBIO" = 1 ]; then
        run sudo mkinitcpio -P && ok "initramfs regenerado con amdgpu+nvme y zstd -3 -T0"
    else
        ok "mkinitcpio.conf ya optimizado"
    fi
fi

# ── 3. Kernel 7.x por defecto, ryzen_smu en ambos kernels y qalc ────────
paso "3. Kernel principal (ryzen_smu) y dependencias faltantes"
PAQ_INST=()
pacman -Qq linux-lts-headers >/dev/null 2>&1 || PAQ_INST+=(linux-lts-headers)
pacman -Qq libqalculate >/dev/null 2>&1 || PAQ_INST+=(libqalculate)
if [ "${#PAQ_INST[@]}" -gt 0 ]; then
    run sudo pacman -S --needed --noconfirm "${PAQ_INST[@]}" && ok "instalados: ${PAQ_INST[*]}"
else
    ok "linux-lts-headers y libqalculate ya instalados"
fi

if [ -r /etc/default/grub ]; then
    GRUB_CAMBIO=0
    if [ -f /boot/vmlinuz-linux ] && ! grep -qE '^GRUB_TOP_LEVEL="/boot/vmlinuz-linux"$' /etc/default/grub; then
        if grep -qE '^#?GRUB_TOP_LEVEL=' /etc/default/grub; then
            run sudo sed -i -E 's|^#?GRUB_TOP_LEVEL=.*|GRUB_TOP_LEVEL="/boot/vmlinuz-linux"|' /etc/default/grub
        else
            [ "$SIMULAR" = 1 ] && echo '  [simular] añadir GRUB_TOP_LEVEL="/boot/vmlinuz-linux" a /etc/default/grub' || printf '\nGRUB_TOP_LEVEL="/boot/vmlinuz-linux"\n' | sudo tee -a /etc/default/grub >/dev/null
        fi
        GRUB_CAMBIO=1
    fi
    CUR_CMD=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub | sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/')
    NEW_CMD="$CUR_CMD"
    for flag in "amd_pstate=active" "amdgpu.ppfeaturemask=0xffffffff" "nowatchdog" "nmi_watchdog=0"; do
        [[ " $NEW_CMD " == *" $flag "* ]] || NEW_CMD="$NEW_CMD $flag"
    done
    NEW_CMD=$(echo "$NEW_CMD" | xargs)
    if [ "$NEW_CMD" != "$CUR_CMD" ]; then
        run sudo sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"$NEW_CMD\"|" /etc/default/grub
        GRUB_CAMBIO=1
    fi
    if [ "$GRUB_CAMBIO" = 1 ]; then
        run sudo grub-mkconfig -o /boot/grub/grub.cfg && ok "GRUB actualizado (linux principal + flags AMD)"
    else
        ok "GRUB ya optimizado"
    fi
fi

# ── 4. Red (BBR), inotify, VFS, NVMe ext4 y Wi-Fi MT7921 ───────────────
paso "4. Red (BBR), memoria/VFS, NVMe y Wi-Fi MediaTek MT7921"
escribir /etc/sysctl.d/99-orion-rendimiento.conf <<'EOF'
# Optimizaciones de red, inotify y caché VFS para ORION.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = 3
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 1024
vm.vfs_cache_pressure = 50
EOF
run sudo sysctl --system >/dev/null && ok "sysctl aplicado (BBR, inotify, vfs_cache_pressure=50)"

escribir /etc/NetworkManager/conf.d/wifi-rendimiento.conf <<'EOF'
# Evita microcortes y latencia en MediaTek MT7921 desactivando power-save Wi-Fi.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[connection]
wifi.powersave = 2
EOF
run sudo nmcli general reload conf 2>/dev/null || true

if [ "$FS_RAIZ" = "ext4" ] && grep -qE '[[:space:]]/[[:space:]]+ext4[[:space:]]+.*relatime' /etc/fstab; then
    if [ "$SIMULAR" = 1 ]; then
        printf '  %s[simular]%s /etc/fstab: respaldar en /etc/fstab.bak-orion y cambiar rw,relatime -> rw,noatime,commit=60 en /\n' "$B" "$R"
    else
        [ -f /etc/fstab.bak-orion ] || sudo cp /etc/fstab /etc/fstab.bak-orion
        sudo sed -i -E 's|^([^#]*[[:space:]]/[[:space:]]+ext4[[:space:]]+)rw,relatime([[:space:]])|\1rw,noatime,commit=60\2|' /etc/fstab
        if sudo findmnt --verify --tab-file /etc/fstab >/dev/null 2>&1; then
            ok "/etc/fstab actualizado (noatime,commit=60 verificado)"
        else
            err "findmnt --verify falló; restaurando /etc/fstab.bak-orion"
            sudo cp /etc/fstab.bak-orion /etc/fstab
        fi
    fi
else
    ok "/etc/fstab sin cambios ($FS_RAIZ)"
fi

# ── 5. Límites de journald/coredump, pacman y makepkg ───────────────────
paso "5. Límites de disco (journald/coredump), pacman y makepkg"
escribir /etc/systemd/journald.conf.d/limite.conf <<'EOF'
[Journal]
SystemMaxUse=150M
RuntimeMaxUse=50M
MaxRetentionSec=14day
EOF
escribir /etc/systemd/coredump.conf.d/limite.conf <<'EOF'
[Coredump]
MaxUse=200M
EOF

if [ -r /etc/pacman.conf ]; then
    PAC_CAMBIO=0
    grep -qE '^Color$' /etc/pacman.conf || { run sudo sed -i -E 's|^#Color$|Color|' /etc/pacman.conf; PAC_CAMBIO=1; }
    grep -qE '^VerbosePkgLists$' /etc/pacman.conf || { run sudo sed -i -E 's|^#VerbosePkgLists$|VerbosePkgLists|' /etc/pacman.conf; PAC_CAMBIO=1; }
    if ! grep -qE '^ILoveCandy$' /etc/pacman.conf; then
        run sudo sed -i -E '/^Color$/a ILoveCandy' /etc/pacman.conf
        PAC_CAMBIO=1
    fi
    if ! grep -qE '^ParallelDownloads = 8$' /etc/pacman.conf; then
        run sudo sed -i -E 's|^#?ParallelDownloads = .*|ParallelDownloads = 8|' /etc/pacman.conf
        PAC_CAMBIO=1
    fi
    [ "$PAC_CAMBIO" = 1 ] && ok "pacman.conf optimizado (Color, ILoveCandy, ParallelDownloads=8)" || ok "pacman.conf ya optimizado"
fi

CORES=$(nproc 2>/dev/null || echo 4)
escribir /etc/makepkg.conf.d/orion.conf <<EOF
# Compilación paralela sin paquetes -debug para AUR (ORION).
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
MAKEFLAGS="-j${CORES}"
OPTIONS=(strip docs !libtool !staticlibs emptydirs zipman purge !debug lto)
EOF

# ── 6. Limpieza quirúrgica (solo con --limpiar) ─────────────────────────
if [ "$LIMPIAR" = 1 ]; then
    paso "6. Limpieza quirúrgica"
    CANDIDATOS=(wlogout hyprshot keyd discord)
    [ "$FS_RAIZ" = "ext4" ] && CANDIDATOS+=(grub-btrfs snapper snap-pac)
    # Paquetes -debug y huérfanos reales
    mapfile -t DEBUG_PKGS < <(pacman -Qq 2>/dev/null | grep -E -- '-debug$' || true)
    QUITAR=()
    for pkg in "${CANDIDATOS[@]}" "${DEBUG_PKGS[@]}"; do
        pacman -Qq "$pkg" >/dev/null 2>&1 && QUITAR+=("$pkg")
    done
    if [ "${#QUITAR[@]}" -gt 0 ]; then
        run sudo pacman -Rns --noconfirm "${QUITAR[@]}" && ok "eliminados: ${QUITAR[*]}"
    else
        ok "no había paquetes redundantes ni -debug instalados"
    fi
    mapfile -t HUERFANOS < <(pacman -Qdtq 2>/dev/null || true)
    if [ "${#HUERFANOS[@]}" -gt 0 ]; then
        aviso "Huérfanos detectados (revisa antes de quitar): ${HUERFANOS[*]}"
    fi
    if command -v paccache >/dev/null 2>&1; then
        run sudo paccache -rk1 && run sudo paccache -ruk0 && ok "caché de pacman limpia"
    fi
    run sudo journalctl --vacuum-size=100M && ok "journald compactado (≤100M)"
    if ls /var/lib/systemd/coredump/*hyprpolkitagent* >/dev/null 2>&1; then
        run sudo rm -f /var/lib/systemd/coredump/*hyprpolkitagent* && ok "coredumps antiguos de hyprpolkitagent eliminados"
    fi
else
    paso "6. Limpieza quirúrgica (omitida)"
    echo "  Ejecuta con --limpiar para quitar paquetes redundantes/-debug y limpiar caché/coredumps."
fi

paso "Listo"
if [ "$SIMULAR" = 1 ]; then
    echo "  Esto fue una simulación. Para aplicar:"
    echo "    ~/dotfiles/instalar/optimizar-sistema.sh --limpiar"
else
    echo "  Reinicia para aplicar kernel 7.x, flags de GRUB, initramfs optimizado y fstab noatime."
    echo "  Luego comprueba con:  ~/.config/hypr/scripts/orion-bench.sh"
fi
