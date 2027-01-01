#!/usr/bin/env bash
# optimizar-sistema.sh: optimizaciones completas de nivel sistema raíz para ORION
# (Arch Linux · Ryzen 5 7520U · Radeon 610M).
# Idempotente: puedes ejecutarlo varias veces; solo toca lo que aún no esté configurado.
#
#   ~/dotfiles/instalar/optimizar-sistema.sh --simular            muestra cada cambio sin tocar nada
#   ~/dotfiles/instalar/optimizar-sistema.sh                      aplica todos los ajustes (sin borrar paquetes)
#   ~/dotfiles/instalar/optimizar-sistema.sh --limpiar            aplica ajustes + limpieza quirúrgica y restos USB
#   ~/dotfiles/instalar/optimizar-sistema.sh --simular --limpiar  simula también la limpieza
set -uo pipefail

SIMULAR=0; LIMPIAR=0
for arg in "$@"; do
    case "$arg" in
        --simular) SIMULAR=1 ;;
        --limpiar) LIMPIAR=1 ;;
        -h|--help)
            sed -n '2,9p' "$0" | sed 's/^# \{0,1\}//'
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

escribir() {  # escribir RUTA [MODO] (contenido por stdin)
    local dst=$1 modo=${2:-644} tmp
    tmp=$(mktemp); cat > "$tmp"
    if cmp -s "$tmp" "$dst" 2>/dev/null; then ok "$dst ya estaba bien"; rm -f "$tmp"; return 0; fi
    if [ "$SIMULAR" = 1 ]; then
        printf '  %s[simular]%s escribir %s (modo %s):\n' "$B" "$R" "$dst" "$modo"
        sed 's/^/      /' "$tmp"; rm -f "$tmp"; return 0
    fi
    sudo install -Dm"$modo" "$tmp" "$dst" && rm -f "$tmp" && ok "escrito $dst"
}

[ "$EUID" -ne 0 ] || { err "Ejecútalo SIN sudo (lo pedirá cuando haga falta)."; exit 1; }
[ "$SIMULAR" = 1 ] || sudo -v || exit 1

FS_RAIZ=$(findmnt -no FSTYPE / 2>/dev/null || echo "ext4")
GRUB_CAMBIO=0

# Helper para actualizar flags dentro de GRUB_CMDLINE_LINUX_DEFAULT
CUR_GRUB_CMD=""
NEW_GRUB_CMD=""
if [ -r /etc/default/grub ]; then
    CUR_GRUB_CMD=$(grep -E '^GRUB_CMDLINE_LINUX_DEFAULT=' /etc/default/grub | sed -E 's/^GRUB_CMDLINE_LINUX_DEFAULT="(.*)"$/\1/')
    NEW_GRUB_CMD="$CUR_GRUB_CMD"
fi

grub_asegurar_flag() {
    local flag=$1
    [[ " $NEW_GRUB_CMD " == *" $flag "* ]] || NEW_GRUB_CMD="$NEW_GRUB_CMD $flag"
}

grub_reemplazar_kv() {
    local clave=$1 valor=$2 actualizado="" tok encontrado=0
    for tok in $NEW_GRUB_CMD; do
        if [[ "$tok" == "${clave}="* ]]; then
            actualizado+="${actualizado:+ }${clave}=${valor}"
            encontrado=1
        else
            actualizado+="${actualizado:+ }${tok}"
        fi
    done
    if [ "$encontrado" = 0 ]; then
        actualizado+="${actualizado:+ }${clave}=${valor}"
    fi
    NEW_GRUB_CMD="$actualizado"
}

# ── 1. Locale completo y reparación de /etc/locale.conf ─────────────────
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

# Corrige typo LANG=es.CO.UTF-8 u otros valores no válidos conservando otras líneas LC_*
LOC_CONF_ACTUAL=$(cat /etc/locale.conf 2>/dev/null || true)
LOC_LANG=$(awk -F= '/^LANG=/{print $2; exit}' /etc/locale.conf 2>/dev/null || true)
if [ "$LOC_LANG" != "es_CO.UTF-8" ]; then
    TMP_LOC=$(mktemp)
    {
        echo "LANG=es_CO.UTF-8"
        if [ -n "$LOC_CONF_ACTUAL" ]; then
            printf '%s\n' "$LOC_CONF_ACTUAL" | grep -vE '^[[:space:]]*LANG=' | grep -vE '^[[:space:]]*$' || true
        fi
    } > "$TMP_LOC"
    escribir /etc/locale.conf < "$TMP_LOC"
    rm -f "$TMP_LOC"
else
    ok "/etc/locale.conf ya tiene LANG=es_CO.UTF-8"
fi

# ── 2. Arranque ultrarrápido, reparación mkinitcpio y Ollama ────────────
paso "2. Arranque ultrarrápido, Ollama y mkinitcpio"
escribir /etc/systemd/system/ollama.service.d/sin-esperar-red.conf <<'EOF'
# Ollama escucha en localhost: no necesita retrasar el arranque esperando red.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Unit]
Wants=
After=local-fs.target
EOF

escribir /etc/systemd/system/ollama.service.d/orion-memoria.conf <<'EOF'
# Mantiene ollama bajo demanda: descarga el modelo de RAM tras 5 min de inactividad.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Service]
Environment="OLLAMA_KEEP_ALIVE=5m"
Environment="OLLAMA_FLASH_ATTENTION=1"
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

    # Asegura EXACTAMENTE una línea activa COMPRESSION="zstd" y una COMPRESSION_OPTIONS=(-3 -T0),
    # sin tocar las líneas comentadas de ejemplo (#COMPRESSION=...).
    CNT_COMP=$(grep -cE '^COMPRESSION=' /etc/mkinitcpio.conf || true)
    CNT_COMP_OK=$(grep -cE '^COMPRESSION="zstd"$' /etc/mkinitcpio.conf || true)
    CNT_OPTS=$(grep -cE '^COMPRESSION_OPTIONS=' /etc/mkinitcpio.conf || true)
    CNT_OPTS_OK=$(grep -cE '^COMPRESSION_OPTIONS=\(-3 -T0\)$' /etc/mkinitcpio.conf || true)

    if [ "$CNT_COMP" -ne 1 ] || [ "$CNT_COMP_OK" -ne 1 ] || [ "$CNT_OPTS" -ne 1 ] || [ "$CNT_OPTS_OK" -ne 1 ]; then
        if [ "$SIMULAR" = 1 ]; then
            printf '  %s[simular]%s limpiar duplicados y dejar 1x COMPRESSION="zstd" y 1x COMPRESSION_OPTIONS=(-3 -T0) en /etc/mkinitcpio.conf (actuales: %s/%s)\n' "$B" "$R" "$CNT_COMP" "$CNT_OPTS"
        else
            TMP_MK=$(mktemp)
            grep -vE '^(COMPRESSION|COMPRESSION_OPTIONS)=' /etc/mkinitcpio.conf > "$TMP_MK"
            printf '\nCOMPRESSION="zstd"\nCOMPRESSION_OPTIONS=(-3 -T0)\n' >> "$TMP_MK"
            sudo install -Dm644 "$TMP_MK" /etc/mkinitcpio.conf
            rm -f "$TMP_MK"
            ok "/etc/mkinitcpio.conf limpiado (1x zstd, 1x -3 -T0)"
        fi
        MK_CAMBIO=1
    fi

    if [ "$MK_CAMBIO" = 1 ]; then
        run sudo mkinitcpio -P && ok "initramfs regenerado con amdgpu+nvme y zstd -3 -T0"
    else
        ok "mkinitcpio.conf ya optimizado y sin duplicados"
    fi
fi

# ── 3. Paquetes del sistema, Kernel 7.x, GRUB y AppArmor ────────────────
paso "3. Paquetes de rendimiento, seguridad y mantenimiento"
PAQ_DESEADOS=(
    linux-lts-headers
    libqalculate
    scx-scheds
    scx-tools
    ananicy-cpp
    rtkit
    realtime-privileges
    apparmor
    smartmontools
    nvme-cli
    rebuild-detector
    libva-utils
    wireless-regdb
    iw
)
PAQ_INST=()
for p in "${PAQ_DESEADOS[@]}"; do
    pacman -Qq "$p" >/dev/null 2>&1 || PAQ_INST+=("$p")
done
if [ "${#PAQ_INST[@]}" -gt 0 ]; then
    run sudo pacman -S --needed --noconfirm "${PAQ_INST[@]}" && ok "instalados: ${PAQ_INST[*]}"
else
    ok "todos los paquetes de rendimiento y seguridad ya instalados"
fi

if [ -r /etc/default/grub ]; then
    if [ -f /boot/vmlinuz-linux ] && ! grep -qE '^GRUB_TOP_LEVEL="/boot/vmlinuz-linux"$' /etc/default/grub; then
        if grep -qE '^#?GRUB_TOP_LEVEL=' /etc/default/grub; then
            run sudo sed -i -E 's|^#?GRUB_TOP_LEVEL=.*|GRUB_TOP_LEVEL="/boot/vmlinuz-linux"|' /etc/default/grub
        else
            [ "$SIMULAR" = 1 ] && echo '  [simular] añadir GRUB_TOP_LEVEL="/boot/vmlinuz-linux" a /etc/default/grub' || printf '\nGRUB_TOP_LEVEL="/boot/vmlinuz-linux"\n' | sudo tee -a /etc/default/grub >/dev/null
        fi
        GRUB_CAMBIO=1
    fi
    for flag in \
        "amd_pstate=active" \
        "amdgpu.ppfeaturemask=0xffffffff" \
        "zswap.enabled=0" \
        "nowatchdog" \
        "nmi_watchdog=0" \
        "lsm=landlock,lockdown,yama,integrity,apparmor,bpf"; do
        grub_asegurar_flag "$flag"
    done
fi

if [ -r /etc/apparmor/parser.conf ] || [ "$SIMULAR" = 1 ]; then
    if [ -r /etc/apparmor/parser.conf ] && ! grep -qE '^[[:space:]]*write-cache([[:space:]]|$)' /etc/apparmor/parser.conf; then
        if grep -qE '^[[:space:]]*#[[:space:]]*write-cache' /etc/apparmor/parser.conf; then
            run sudo sed -i -E 's|^[[:space:]]*#[[:space:]]*(write-cache.*)|\1|' /etc/apparmor/parser.conf
        else
            [ "$SIMULAR" = 1 ] && echo "  [simular] añadir write-cache a /etc/apparmor/parser.conf" || printf '\nwrite-cache\n' | sudo tee -a /etc/apparmor/parser.conf >/dev/null
        fi
        ok "AppArmor write-cache activado"
    else
        ok "AppArmor write-cache ya activo (o pendiente de instalar paquete)"
    fi
fi
if [ "$SIMULAR" = 1 ] || pacman -Qq apparmor >/dev/null 2>&1; then
    run sudo systemctl enable --quiet apparmor.service && ok "apparmor.service habilitado"
fi

# ── 4. sched-ext (scx_lavd), ananicy-cpp, Audio RT y límites nofile ─────
paso "4. Planificador sched-ext (scx_lavd), ananicy-cpp, Audio RT y límites nofile"
escribir /etc/scx_loader/config.toml <<'EOF'
# Planificador BPF sched-ext orientado a baja latencia e interactividad (ORION).
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
default_sched = "scx_lavd"
default_mode = "Auto"

[scheds.scx_lavd]
auto_mode = ["--autopower"]
gaming_mode = ["--performance"]
lowlatency_mode = ["--performance"]
powersave_mode = ["--powersave"]
EOF

if [ "$SIMULAR" = 1 ] || pacman -Qq scx-tools >/dev/null 2>&1; then
    run sudo systemctl enable --quiet scx_loader.service && ok "scx_loader.service habilitado (scx_lavd)"
    if [ -d /sys/kernel/sched_ext ] && [ "$SIMULAR" = 0 ]; then
        sudo systemctl restart scx_loader.service && ok "scx_loader activo en kernel actual" || aviso "scx_loader falló al iniciar ahora; se activará tras reiniciar"
    elif [ ! -d /sys/kernel/sched_ext ]; then
        aviso "Este kernel no expone /sys/kernel/sched_ext todavía; scx_lavd se activará al arrancar linux 7.x"
    fi
fi

escribir /etc/ananicy.d/99-orion.rules <<'EOF'
# Prioridades personalizadas para escritorio fluido, juegos y compilación en segundo plano (ORION).
# Sin type=LowLatency_RT/Game para evitar que 00-types.types de cachyos-ananicy-rules sobrescriba los nice.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
{ "name": "Hyprland", "nice": -5 }
{ "name": "qs", "nice": -3 }
{ "name": "pipewire", "type": "LowLatency_RT", "nice": -11 }
{ "name": "pipewire-pulse", "type": "LowLatency_RT", "nice": -11 }
{ "name": "wireplumber", "type": "LowLatency_RT", "nice": -11 }
{ "name": "easyeffects", "nice": -5 }
# Juegos y capas Proton/gamescope: máxima prioridad en CPU/IO
{ "name": "gamescope", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "gamescope-wl", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "wineserver", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "wine64-preloader", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "wine-preloader", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "reaper", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "GeometryDash.exe", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "ItTakesTwo.exe", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
{ "name": "OLGame.exe", "nice": -10, "ioclass": "best-effort", "ionice": 0 }
# Evita que apps de escritorio y navegadores compitan con juegos
{ "name": "opera", "nice": 0 }
{ "name": "firefox", "nice": 0 }
{ "name": "vesktop", "nice": 0 }
{ "name": "zapzap", "nice": 5 }
{ "name": "QtWebEngineProc", "nice": 5 }
{ "name": "spotify", "nice": 0 }
{ "name": "electron", "nice": 0 }
{ "name": "kdeconnectd", "nice": 0 }
{ "name": "udiskie", "nice": 0 }
# Tareas en segundo plano que no deben robar CPU/IO durante partidas
{ "name": "steamwebhelper", "type": "BG_CPUIO", "nice": 15 }
{ "name": "fossilize_replay", "type": "BG_CPUIO" }
{ "name": "syncthing", "type": "BG_CPUIO" }
{ "name": "cc1plus", "type": "BG_CPUIO" }
{ "name": "cc1", "type": "BG_CPUIO" }
{ "name": "clang", "type": "BG_CPUIO" }
{ "name": "rustc", "type": "BG_CPUIO" }
{ "name": "ld", "type": "BG_CPUIO" }
{ "name": "mold", "type": "BG_CPUIO" }
{ "name": "makepkg", "type": "BG_CPUIO" }
{ "name": "ninja", "type": "BG_CPUIO" }
{ "name": "make", "type": "BG_CPUIO" }
EOF

if [ "$SIMULAR" = 1 ] || pacman -Qq ananicy-cpp >/dev/null 2>&1; then
    if command -v yay >/dev/null 2>&1 && ! pacman -Qq cachyos-ananicy-rules >/dev/null 2>&1; then
        run yay -S --needed --noconfirm cachyos-ananicy-rules && ok "cachyos-ananicy-rules instalado" || aviso "No se pudo instalar cachyos-ananicy-rules (se usan las reglas 99-orion.rules)"
    fi
    run sudo systemctl enable --now --quiet ananicy-cpp.service && ok "ananicy-cpp.service habilitado y activo"
    if [ "$SIMULAR" = 0 ]; then
        sudo systemctl restart ananicy-cpp.service && ok "ananicy-cpp reiniciado con nuevas reglas" || true
    fi
fi

if [ "$SIMULAR" = 1 ] || pacman -Qq rtkit >/dev/null 2>&1; then
    run sudo systemctl start rtkit-daemon.service && ok "rtkit-daemon.service activo (activación D-Bus)"
fi

if id -nG "$USER" | grep -qw realtime; then
    ok "$USER ya pertenece al grupo realtime"
elif getent group realtime >/dev/null 2>&1 || [ "$SIMULAR" = 1 ]; then
    run sudo usermod -aG realtime "$USER" && ok "$USER añadido al grupo realtime (activo al iniciar sesión)"
fi

escribir /etc/security/limits.d/99-orion-limits.conf <<'EOF'
# Límites altos de archivos abiertos para Steam/Proton (Esync), IDEs y desarrollo.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
* soft nofile 65536
* hard nofile 524288
EOF

escribir /etc/systemd/system.conf.d/99-orion-nofile.conf <<'EOF'
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Manager]
DefaultLimitNOFILE=65536:524288
EOF

escribir /etc/systemd/user.conf.d/99-orion-nofile.conf <<'EOF'
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Manager]
DefaultLimitNOFILE=65536:524288
EOF

# ── 5. Red (BBR), DNS sin LLMNR, hosts, Wi-Fi MT7921, NVMe y UFW ───────
paso "5. Red (BBR), zram 12 GiB, DNS sin LLMNR, hosts, Wi-Fi MT7921, NVMe y silencio UFW"
escribir /etc/systemd/zram-generator.conf <<'EOF'
[zram0]
zram-size = min(ram, 12288)
compression-algorithm = zstd
swap-priority = 100
EOF

JP_SRC="$HOME/dotfiles/potencia/juego-potencia.service"
JP_BIN_SRC="$HOME/dotfiles/potencia/juego-potencia"
JP_CAMBIO=0
if [ -f /etc/systemd/system/juego-potencia.service ] && [ -f "$JP_SRC" ]; then
    if ! cmp -s "$JP_SRC" /etc/systemd/system/juego-potencia.service; then
        escribir /etc/systemd/system/juego-potencia.service < "$JP_SRC"
        run sudo systemctl daemon-reload
        ok "juego-potencia.service actualizado con endurecimiento systemd"
        JP_CAMBIO=1
    else
        ok "juego-potencia.service ya endurecido"
    fi
fi
if [ -f /usr/local/bin/juego-potencia ] && [ -f "$JP_BIN_SRC" ]; then
    if ! cmp -s "$JP_BIN_SRC" /usr/local/bin/juego-potencia; then
        escribir /usr/local/bin/juego-potencia 755 < "$JP_BIN_SRC"
        ok "/usr/local/bin/juego-potencia actualizado"
        JP_CAMBIO=1
    else
        ok "/usr/local/bin/juego-potencia ya estaba al día"
    fi
fi
if [ "$JP_CAMBIO" = 1 ] && [ "$SIMULAR" = 0 ]; then
    sudo systemctl restart juego-potencia.service && ok "juego-potencia.service reiniciado" || true
fi

escribir /etc/sysctl.d/99-orion-rendimiento.conf <<'EOF'
# Optimizaciones de red (BBR + fq + buffers 32M + baja latencia + UDP/QUIC), inotify y caché VFS para ORION.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
net.core.default_qdisc = fq
net.ipv4.tcp_congestion_control = bbr
net.ipv4.tcp_fastopen = 3
net.ipv4.tcp_mtu_probing = 1
net.ipv4.tcp_slow_start_after_idle = 0
net.ipv4.tcp_no_metrics_save = 1
net.ipv4.tcp_tw_reuse = 1
net.ipv4.tcp_fin_timeout = 15
net.ipv4.tcp_notsent_lowat = 262144
net.ipv4.tcp_max_syn_backlog = 8192
net.core.somaxconn = 8192
net.core.rmem_default = 1048576
net.core.wmem_default = 1048576
net.core.rmem_max = 33554432
net.core.wmem_max = 33554432
net.core.optmem_max = 262144
net.ipv4.tcp_rmem = 4096 262144 33554432
net.ipv4.tcp_wmem = 4096 131072 33554432
net.ipv4.udp_rmem_min = 16384
net.ipv4.udp_wmem_min = 16384
net.core.netdev_max_backlog = 16384
net.core.netdev_budget = 600
net.core.netdev_budget_usecs = 8000
fs.inotify.max_user_watches = 524288
fs.inotify.max_user_instances = 1024
vm.vfs_cache_pressure = 50
vm.swappiness = 180
vm.watermark_boost_factor = 0
vm.watermark_scale_factor = 125
vm.page-cluster = 0
EOF

escribir /etc/sysctl.d/99-orion-seguridad.conf <<'EOF'
# Endurecimiento básico del kernel y red para portátil (ORION).
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
kernel.kptr_restrict = 1
kernel.dmesg_restrict = 1
kernel.yama.ptrace_scope = 1
net.ipv4.tcp_syncookies = 1
net.ipv4.conf.all.rp_filter = 1
net.ipv4.conf.default.rp_filter = 1
net.ipv4.conf.all.accept_redirects = 0
net.ipv4.conf.default.accept_redirects = 0
net.ipv6.conf.all.accept_redirects = 0
net.ipv6.conf.default.accept_redirects = 0
net.ipv4.conf.all.send_redirects = 0
net.ipv4.conf.default.send_redirects = 0
fs.protected_hardlinks = 1
fs.protected_symlinks = 1
fs.suid_dumpable = 0
EOF
# Elimina 99-vm-zram.conf duplicado (sus 4 claves ya viven en 99-orion-rendimiento.conf)
if [ -f /etc/sysctl.d/99-vm-zram.conf ]; then
    run sudo rm -f /etc/sysctl.d/99-vm-zram.conf && ok "eliminado /etc/sysctl.d/99-vm-zram.conf duplicado"
fi
run sudo sysctl --system >/dev/null && ok "sysctl aplicado (BBR, buffers 32M, seguridad kernel, zram)"

# Estabilidad Bluetooth en MediaTek MT7921: desactiva autosuspend de btusb
escribir /etc/modprobe.d/99-orion-btusb.conf <<'EOF'
# Evita microcortes y avisos "Missing completion reports" en MediaTek MT7921.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
options btusb enable_autosuspend=n
EOF

# Tapa del portátil coherente con suspend-then-hibernate (evita drenar batería en s2idle)
escribir /etc/systemd/logind.conf.d/99-orion-tapa.conf <<'EOF'
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Login]
HandleLidSwitch=suspend-then-hibernate
HandleLidSwitchExternalPower=suspend
EOF

# earlyoom: prioriza también Opera GX para evitar congelaciones
if [ -f /etc/default/earlyoom ] && ! grep -q '|opera' /etc/default/earlyoom; then
    escribir /etc/default/earlyoom <<'EOF'
# earlyoom: si la RAM y la swap (zram) se acaban, cierra UN proceso antes de que el equipo se congele.
EARLYOOM_ARGS="-m 5 -s 10 -r 3600 -n --avoid (^|/)(init|systemd|sddm|Hyprland|Xwayland|qs|kitty|zsh|pipewire|pipewire-pulse|wireplumber|hypridle|dbus-daemon|dbus-broker)$ --prefer (^|/)(Isolated.Web.Co|Web.Content|QtWebEngineProc|electron|code-oss|vesktop|zapzap|java|opera)$"
EOF
    run sudo systemctl restart earlyoom.service 2>/dev/null || true
fi

# Desactiva tailscaled del arranque si está deslogueado (~930 ms menos en boot + 75 MiB RAM)
if systemctl is-enabled --quiet tailscaled.service 2>/dev/null; then
    if command -v tailscale >/dev/null 2>&1 && tailscale status 2>&1 | grep -qi "logged out"; then
        run sudo systemctl disable tailscaled.service && ok "tailscaled.service deshabilitado del arranque (está deslogueado)"
    fi
fi

# Desactiva LLMNR (cierra puerto 5355), prioriza IPv4, amplía caché DNS y serve-stale en systemd-resolved
RES_CONF=/etc/systemd/resolved.conf.d/dns-cifrado.conf
RES_HASH_ANTES=""
[ -r "$RES_CONF" ] && RES_HASH_ANTES=$(sha256sum "$RES_CONF" | awk '{print $1}')
escribir "$RES_CONF" <<'EOF'
# DNS cifrado (DNS-over-TLS) con caché ampliada y serve-stale, sin LLMNR.
# Servidores IPv4 primero (Quad9 + Cloudflare) e IPv6 al final para evitar timeouts en redes sin IPv6 global.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Resolve]
DNS=9.9.9.9#dns.quad9.net 149.112.112.112#dns.quad9.net 1.1.1.1#cloudflare-dns.com 1.0.0.1#cloudflare-dns.com 2620:fe::fe#dns.quad9.net 2606:4700:4700::1111#cloudflare-dns.com
FallbackDNS=
Domains=~.
DNSOverTLS=yes
DNSSEC=no
LLMNR=no
Cache=yes
DNSCacheSize=8192
StaleRetentionSec=1d
EOF
RES_HASH_DESPUES=""
[ -r "$RES_CONF" ] && RES_HASH_DESPUES=$(sha256sum "$RES_CONF" | awk '{print $1}')
if [ "$SIMULAR" = 0 ] && [ "$RES_HASH_ANTES" != "$RES_HASH_DESPUES" ]; then
    run sudo systemctl restart systemd-resolved.service && ok "systemd-resolved reiniciado (caché 8192, serve-stale, IPv4 primero)"
fi

# Preferencia global IPv4 en /etc/gai.conf (evita esperas de 200 ms cuando el router anuncia IPv6 sin salida)
if [ -r /etc/gai.conf ]; then
    if grep -qE '^[[:space:]]*precedence[[:space:]]+::ffff:0:0/96[[:space:]]+100([[:space:]]|$)' /etc/gai.conf; then
        ok "/etc/gai.conf ya prioriza IPv4 sobre IPv6 sin salida"
    elif [ "$SIMULAR" = 1 ]; then
        printf '  %s[simular]%s activar "precedence ::ffff:0:0/96  100" en /etc/gai.conf\n' "$B" "$R"
    else
        [ -f /etc/gai.conf.bak-orion ] || sudo cp /etc/gai.conf /etc/gai.conf.bak-orion
        if grep -qE '^[[:space:]]*#[[:space:]]*precedence[[:space:]]+::ffff:0:0/96[[:space:]]+100([[:space:]]|$)' /etc/gai.conf; then
            sudo sed -i -E 's|^[[:space:]]*#[[:space:]]*(precedence[[:space:]]+::ffff:0:0/96[[:space:]]+100)|\1|' /etc/gai.conf
        else
            printf '\n# Priorizar IPv4 para evitar retrasos de conexión en redes con IPv6 local sin salida (ORION)\nprecedence ::ffff:0:0/96  100\n' | sudo tee -a /etc/gai.conf >/dev/null
        fi
        ok "/etc/gai.conf actualizado (precedence ::ffff:0:0/96 100)"
    fi
fi

# Entrada 127.0.1.1 en /etc/hosts
MI_HOST=$(tr -d '[:space:]' </etc/hostname 2>/dev/null || hostname 2>/dev/null || true)
if [ -n "$MI_HOST" ]; then
    if grep -qE "^127\.0\.1\.1[[:space:]]+.*\\b${MI_HOST}\\b" /etc/hosts 2>/dev/null; then
        ok "/etc/hosts ya mapea $MI_HOST"
    else
        if [ "$SIMULAR" = 1 ]; then
            printf '  %s[simular]%s añadir "127.0.1.1 %s.localdomain %s" a /etc/hosts\n' "$B" "$R" "$MI_HOST" "$MI_HOST"
        else
            printf '127.0.1.1\t%s.localdomain %s\n' "$MI_HOST" "$MI_HOST" | sudo tee -a /etc/hosts >/dev/null
            ok "añadido 127.0.1.1 $MI_HOST a /etc/hosts"
        fi
    fi
fi

escribir /etc/NetworkManager/conf.d/wifi-rendimiento.conf <<'EOF'
# Evita microcortes y latencia en MediaTek MT7921 desactivando power-save Wi-Fi.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[connection]
wifi.powersave = 2
EOF
run sudo nmcli general reload conf 2>/dev/null || true

# Dominio regulatorio Wi-Fi (CO) y optimización PCIe ASPM para MediaTek MT7921E
escribir /etc/conf.d/wireless-regdom <<'EOF'
# Dominio regulatorio Wi-Fi para Colombia (desbloquea canales y potencia legal en 5 GHz).
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
WIRELESS_REGDOM="CO"
EOF

escribir /etc/modprobe.d/99-orion-wifi-mt7921.conf <<'EOF'
# Optimización Wi-Fi MediaTek MT7921E (ORION): desactiva PCIe ASPM (menos jitter/latencia) y fija regdom CO.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
options mt7921e disable_aspm=1
options cfg80211 ieee80211_regdom=CO
EOF

escribir /etc/udev/rules.d/80-wifi-mt7921-rendimiento.rules <<'EOF'
# Mantiene la tarjeta PCIe MediaTek MT7921 (14c3:7961) sin suspensión runtime ni ASPM L0s/L1.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
ACTION=="add|bind", SUBSYSTEM=="pci", ATTR{vendor}=="0x14c3", ATTR{device}=="0x7961", ATTR{power/control}="on", TEST=="link/l0s_aspm", ATTR{link/l0s_aspm}="0", TEST=="link/l1_aspm", ATTR{link/l1_aspm}="0"
EOF

if [ "$SIMULAR" = 0 ]; then
    sudo udevadm control --reload 2>/dev/null || true
    command -v iw >/dev/null 2>&1 && sudo iw reg set CO 2>/dev/null || true
    for d in /sys/bus/pci/devices/*; do
        if [ "$(cat "$d/vendor" 2>/dev/null)" = "0x14c3" ] && [ "$(cat "$d/device" 2>/dev/null)" = "0x7961" ]; then
            [ -w "$d/power/control" ] && sudo sh -c "echo on > '$d/power/control'" 2>/dev/null || true
            [ -w "$d/link/l0s_aspm" ] && sudo sh -c "echo 0 > '$d/link/l0s_aspm'" 2>/dev/null || true
            [ -w "$d/link/l1_aspm" ] && sudo sh -c "echo 0 > '$d/link/l1_aspm'" 2>/dev/null || true
        fi
    done
    ok "regdom CO y PCIe MT7921E sin ASPM aplicados en caliente (disable_aspm=1 completo tras reiniciar)"
fi

# Bluetooth: reconexión rápida, experimental (batería en dispositivos BLE) y auto-enable
if [ -r /etc/bluetooth/main.conf ]; then
    BT_RESULT=$(python3 - <<'PY'
from pathlib import Path
import re

path = Path("/etc/bluetooth/main.conf")
text = path.read_text()
orig = text

desired = {
    "General": {
        "FastConnectable": "true",
        "Experimental": "true",
    },
    "Policy": {
        "AutoEnable": "true",
        "ReconnectAttempts": "7",
    },
}

def set_in_section(content, section, key, val):
    lines = content.splitlines(keepends=True)
    header_pat = re.compile(rf'^\s*\[{re.escape(section)}\]\s*$')
    any_sec_pat = re.compile(r'^\s*\[[^\]]+\]\s*$')
    key_pat = re.compile(rf'^\s*#?\s*{re.escape(key)}\s*=')
    start = None
    end = len(lines)
    for i, line in enumerate(lines):
        if start is None:
            if header_pat.match(line):
                start = i
        elif any_sec_pat.match(line):
            end = i
            break
    new_line = f"{key} = {val}\n"
    if start is None:
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        lines.extend([f"\n[{section}]\n", new_line])
        return "".join(lines)
    for i in range(start + 1, end):
        if key_pat.match(lines[i]):
            if lines[i].strip() == f"{key} = {val}":
                return content
            lines[i] = new_line
            return "".join(lines)
    lines.insert(start + 1, new_line)
    return "".join(lines)

for sec, items in desired.items():
    for k, v in items.items():
        text = set_in_section(text, sec, k, v)

if text == orig:
    print("OK")
else:
    print("CAMBIO")
PY
)
    if [ "$BT_RESULT" = "CAMBIO" ]; then
        if [ "$SIMULAR" = 1 ]; then
            printf '  %s[simular]%s actualizar /etc/bluetooth/main.conf (FastConnectable=true, Experimental=true, AutoEnable=true, ReconnectAttempts=7)\n' "$B" "$R"
        else
            [ -f /etc/bluetooth/main.conf.bak-orion ] || sudo cp /etc/bluetooth/main.conf /etc/bluetooth/main.conf.bak-orion
            sudo python3 - <<'PY'
from pathlib import Path
import re

path = Path("/etc/bluetooth/main.conf")
text = path.read_text()
desired = {
    "General": {"FastConnectable": "true", "Experimental": "true"},
    "Policy": {"AutoEnable": "true", "ReconnectAttempts": "7"},
}
def set_in_section(content, section, key, val):
    lines = content.splitlines(keepends=True)
    header_pat = re.compile(rf'^\s*\[{re.escape(section)}\]\s*$')
    any_sec_pat = re.compile(r'^\s*\[[^\]]+\]\s*$')
    key_pat = re.compile(rf'^\s*#?\s*{re.escape(key)}\s*=')
    start = None
    end = len(lines)
    for i, line in enumerate(lines):
        if start is None:
            if header_pat.match(line):
                start = i
        elif any_sec_pat.match(line):
            end = i
            break
    new_line = f"{key} = {val}\n"
    if start is None:
        if lines and not lines[-1].endswith("\n"):
            lines[-1] += "\n"
        lines.extend([f"\n[{section}]\n", new_line])
        return "".join(lines)
    for i in range(start + 1, end):
        if key_pat.match(lines[i]):
            lines[i] = new_line
            return "".join(lines)
    lines.insert(start + 1, new_line)
    return "".join(lines)
for sec, items in desired.items():
    for k, v in items.items():
        text = set_in_section(text, sec, k, v)
path.write_text(text)
PY
            sudo systemctl restart bluetooth.service 2>/dev/null || true
            ok "/etc/bluetooth/main.conf optimizado y bluetooth reiniciado"
        fi
    else
        ok "/etc/bluetooth/main.conf ya optimizado"
    fi
fi

# Silenciar spam normal de UFW (multicast IPv6 Syncthing e IGMP del router)
UFW_CAMBIO=0
if command -v ufw >/dev/null 2>&1; then
    if [ "$SIMULAR" = 1 ] || ! sudo ufw status 2>/dev/null | grep -q 'ff12::8384'; then
        run sudo ufw allow proto udp from fe80::/10 to ff12::8384 port 21027 comment 'Syncthing IPv6 (red local)' >/dev/null
        ok "regla UFW añadida para descubrimiento IPv6 local de Syncthing"
        UFW_CAMBIO=1
    else
        ok "regla UFW para Syncthing IPv6 ya existe"
    fi
fi

if [ -r /etc/ufw/before.rules ]; then
    if grep -qE '^-A ufw-before-input -p igmp -d 224\.0\.0\.0/4 -j ACCEPT' /etc/ufw/before.rules 2>/dev/null; then
        ok "/etc/ufw/before.rules ya permite IGMP multicast local"
    else
        if [ "$SIMULAR" = 1 ]; then
            printf '  %s[simular]%s respaldar /etc/ufw/before.rules y añadir "-A ufw-before-input -p igmp -d 224.0.0.0/4 -j ACCEPT" antes del primer COMMIT\n' "$B" "$R"
        else
            [ -f /etc/ufw/before.rules.bak-orion ] || sudo cp /etc/ufw/before.rules /etc/ufw/before.rules.bak-orion
            TMP_UFW=$(mktemp)
            sudo awk '
                !done && /^COMMIT$/ {
                    print ""
                    print "# Permitir IGMP del router local sin llenar el journal (ORION)"
                    print "-A ufw-before-input -p igmp -d 224.0.0.0/4 -j ACCEPT"
                    done=1
                }
                { print }
            ' /etc/ufw/before.rules > "$TMP_UFW"
            sudo install -Dm640 "$TMP_UFW" /etc/ufw/before.rules
            rm -f "$TMP_UFW"
            ok "/etc/ufw/before.rules actualizado (IGMP sin spam)"
        fi
        UFW_CAMBIO=1
    fi
fi
[ "$UFW_CAMBIO" = 1 ] && command -v ufw >/dev/null 2>&1 && run sudo ufw reload >/dev/null && ok "UFW recargado"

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

# /boot bajo demanda (automount): saca boot.mount de la cadena crítica del arranque (~320 ms)
if grep -qE '[[:space:]]/boot[[:space:]]+vfat[[:space:]]' /etc/fstab && ! grep -qE '[[:space:]]/boot[[:space:]]+vfat[[:space:]]+.*x-systemd\.automount' /etc/fstab; then
    if [ "$SIMULAR" = 1 ]; then
        printf '  %s[simular]%s /etc/fstab: añadir noauto,x-systemd.automount a /boot\n' "$B" "$R"
    else
        [ -f /etc/fstab.bak-orion ] || sudo cp /etc/fstab /etc/fstab.bak-orion
        sudo sed -i -E 's|^([^#]*[[:space:]]/boot[[:space:]]+vfat[[:space:]]+rw,)relatime|\1relatime,noauto,x-systemd.automount|' /etc/fstab
        if sudo findmnt --verify --tab-file /etc/fstab >/dev/null 2>&1; then
            ok "/etc/fstab actualizado (/boot con automount verificado)"
        else
            err "findmnt --verify falló al añadir automount a /boot; restaurando respaldo"
            sudo cp /etc/fstab.bak-orion /etc/fstab
        fi
    fi
fi

# ── 6. Hibernación real en ext4 (/swapfile 16 GiB, pri=1) ───────────────
paso "6. Hibernación funcional ($FS_RAIZ)"
if [ "$FS_RAIZ" = "ext4" ]; then
    SWAP_DISCO=$(swapon --show=NAME --noheadings 2>/dev/null | grep -v zram || true)
    if [ ! -f /swapfile ] && [ -z "$SWAP_DISCO" ]; then
        if [ "$SIMULAR" = 1 ]; then
            printf '  %s[simular]%s crear /swapfile de 16 GiB con dd, chmod 600 y mkswap\n' "$B" "$R"
        else
            sudo dd if=/dev/zero of=/swapfile bs=1M count=16384 status=progress && \
            sudo chmod 600 /swapfile && \
            sudo mkswap /swapfile >/dev/null && \
            ok "/swapfile de 16 GiB creado"
        fi
    else
        ok "swap en disco ya existe (${SWAP_DISCO:-/swapfile})"
    fi

    if [ -f /swapfile ] || [ "$SIMULAR" = 1 ]; then
        if ! grep -qE '^[[:space:]]*/swapfile[[:space:]]' /etc/fstab; then
            if [ "$SIMULAR" = 1 ]; then
                printf '  %s[simular]%s añadir "/swapfile none swap defaults,pri=1 0 0" a /etc/fstab\n' "$B" "$R"
            else
                [ -f /etc/fstab.bak-orion ] || sudo cp /etc/fstab /etc/fstab.bak-orion
                printf '\n# Hibernación: swapfile de 16 GiB con prioridad inferior a zram.\n/swapfile\tnone\tswap\tdefaults,pri=1\t0 0\n' | sudo tee -a /etc/fstab >/dev/null
                if sudo findmnt --verify --tab-file /etc/fstab >/dev/null 2>&1; then
                    ok "/swapfile añadido a /etc/fstab"
                else
                    err "findmnt --verify falló al añadir /swapfile; restaurando respaldo"
                    sudo cp /etc/fstab.bak-orion /etc/fstab
                fi
            fi
        else
            ok "/swapfile ya figura en /etc/fstab"
        fi

        if [ "$SIMULAR" = 0 ] && ! swapon --show=NAME --noheadings 2>/dev/null | grep -qx /swapfile; then
            sudo swapon -p 1 /swapfile && ok "/swapfile activado (pri=1)"
        fi

        RAIZ_UUID=$(findmnt -no UUID / 2>/dev/null || true)
        if [ "$SIMULAR" = 0 ] && [ -f /swapfile ] && [ -n "$RAIZ_UUID" ] && command -v filefrag >/dev/null 2>&1; then
            RESUME_OFF=$(sudo filefrag -v /swapfile 2>/dev/null | awk '$1=="0:" {gsub(/\./,"",$4); print $4; exit}')
            if [ -n "$RESUME_OFF" ]; then
                grub_reemplazar_kv "resume" "UUID=${RAIZ_UUID}"
                grub_reemplazar_kv "resume_offset" "$RESUME_OFF"
            fi
        elif [ "$SIMULAR" = 1 ] && [ -n "$RAIZ_UUID" ]; then
            printf '  %s[simular]%s calcular resume_offset con filefrag y añadir resume=UUID=%s resume_offset=<OFFSET> a GRUB\n' "$B" "$R" "$RAIZ_UUID"
        fi
    fi

    escribir /etc/systemd/sleep.conf.d/hibernar.conf <<'EOF'
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
[Sleep]
HibernateDelaySec=2h
EOF
else
    ok "raíz $FS_RAIZ: la hibernación se gestiona en sistema-base.sh"
fi

# Aplicar cambios consolidados a GRUB una sola vez
if [ -r /etc/default/grub ]; then
    NEW_GRUB_CMD=$(echo "$NEW_GRUB_CMD" | xargs)
    if [ -n "$NEW_GRUB_CMD" ] && [ "$NEW_GRUB_CMD" != "$CUR_GRUB_CMD" ]; then
        if [ "$SIMULAR" = 1 ]; then
            printf '  %s[simular]%s GRUB_CMDLINE_LINUX_DEFAULT="%s"\n' "$B" "$R" "$NEW_GRUB_CMD"
        else
            sudo sed -i -E "s|^GRUB_CMDLINE_LINUX_DEFAULT=.*|GRUB_CMDLINE_LINUX_DEFAULT=\"$NEW_GRUB_CMD\"|" /etc/default/grub
        fi
        GRUB_CAMBIO=1
    fi
fi

# ── 7. Salud NVMe (smartd), journald/coredump, pacman y makepkg ─────────
paso "7. Salud NVMe (smartd), límites de disco, pacman y makepkg"
escribir /usr/local/bin/aviso-disco 755 <<'EOF'
#!/bin/sh
# Lo llama smartd (-M exec) cuando el SSD da un aviso.
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
dbus-send --system / net.nuetzlich.SystemNotifications.Notify \
    "string:⚠ Disco: ${SMARTD_FAILTYPE:-aviso}" "string:${SMARTD_MESSAGE:-smartd detectó un problema} · haz respaldo: respaldo ahora"
EOF

DISCO_NVME=$(lsblk -dno NAME,TYPE | awk '$2=="disk" && $1 ~ /^nvme/ {print "/dev/"$1; exit}')
escribir /etc/smartd.conf <<EOF
# smartd: vigila la salud del SSD y avisa en el escritorio (/usr/local/bin/aviso-disco).
# Gestionado desde ~/dotfiles/instalar/optimizar-sistema.sh
${DISCO_NVME:-DEVICESCAN} -a -W 0,60,75 -m <nomailer> -M exec /usr/local/bin/aviso-disco
EOF

if [ "$SIMULAR" = 1 ] || pacman -Qq smartmontools >/dev/null 2>&1; then
    run sudo systemctl enable --now --quiet smartd.service && ok "smartd.service habilitado y activo"
fi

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

# ── 8. Tema de inicio de sesión SDDM (ayu-glass · Obsidian Atelier) ────
paso "8. Tema de inicio de sesión SDDM (ayu-glass)"
SDDM_SRC="$HOME/dotfiles/hypr/.config/hypr/temas-arranque"
SDDM_DST="/usr/share/sddm/themes/ayu-glass"
if [ -d "$SDDM_SRC/sddm-ayu" ]; then
    for archivo in Main.qml theme.conf metadata.desktop; do
        [ -f "$SDDM_SRC/sddm-ayu/$archivo" ] && escribir "$SDDM_DST/$archivo" < "$SDDM_SRC/sddm-ayu/$archivo"
    done
    # Solo inicializar Tema.qml si aún no existe (sincronizar-sddm.sh gestiona el activo)
    if [ ! -f "$SDDM_DST/Tema.qml" ] && [ -f "$SDDM_SRC/sddm-ayu/Tema.qml" ]; then
        escribir "$SDDM_DST/Tema.qml" < "$SDDM_SRC/sddm-ayu/Tema.qml"
    fi
    [ -f "$SDDM_SRC/sincronizar-sddm.sh" ] && escribir /usr/local/bin/sincronizar-sddm.sh 755 < "$SDDM_SRC/sincronizar-sddm.sh"
    if [ -f "$SDDM_SRC/sddm-tema@.service" ]; then
        escribir /etc/systemd/system/sddm-tema@.service < "$SDDM_SRC/sddm-tema@.service"
        if [ "$SIMULAR" = 0 ]; then
            sudo systemctl daemon-reload
            sudo systemctl enable --quiet "sddm-tema@${USER}.service" 2>/dev/null || true
            [ -x /usr/local/bin/sincronizar-sddm.sh ] && sudo /usr/local/bin/sincronizar-sddm.sh "$USER" || true
        else
            printf '  %s[simular]%s habilitar sddm-tema@%s.service y ejecutar sincronizar-sddm.sh\n' "$B" "$R" "$USER"
        fi
    fi
    escribir /etc/sddm.conf.d/10-tema.conf <<'EOF'
[General]
Numlock=on

[Theme]
Current=ayu-glass
CursorTheme=Bibata-Modern-Ice
CursorSize=24
Font=Adwaita Sans
EOF
    ok "SDDM ayu-glass actualizado (conservando Tema.qml y fondo sincronizados)"
fi

# ── 9. Limpieza quirúrgica (solo con --limpiar) ─────────────────────────
if [ "$LIMPIAR" = 1 ]; then
    paso "9. Limpieza quirúrgica y retirada de respaldo USB heredado"
    CANDIDATOS=(wlogout hyprshot keyd)
    [ "$FS_RAIZ" = "ext4" ] && CANDIDATOS+=(grub-btrfs snapper snap-pac)
    if grep -q "AuthenticAMD" /proc/cpuinfo 2>/dev/null; then
        CANDIDATOS+=(intel-ucode)
    fi
    # Mendocino (Ryzen 5 7520U: family 23 / 0x17, model 160 / 0xA0) no es soportado por ryzen_smu ni ryzenadj
    if grep -qE '^cpu family[[:space:]]*:[[:space:]]*23$' /proc/cpuinfo 2>/dev/null \
       && grep -qE '^model[[:space:]]*:[[:space:]]*160$' /proc/cpuinfo 2>/dev/null; then
        CANDIDATOS+=(ryzen_smu-dkms-git ryzenadj)
    fi

    mapfile -t DEBUG_PKGS < <(pacman -Qq 2>/dev/null | grep -E -- '-debug$' || true)
    QUITAR=()
    for pkg in "${CANDIDATOS[@]}" "${DEBUG_PKGS[@]}"; do
        pacman -Qq "$pkg" >/dev/null 2>&1 && QUITAR+=("$pkg")
    done
    if [ "${#QUITAR[@]}" -gt 0 ]; then
        run sudo pacman -Rns --noconfirm "${QUITAR[@]}" && ok "eliminados: ${QUITAR[*]}"
        [[ " ${QUITAR[*]} " == *" intel-ucode "* ]] && GRUB_CAMBIO=1
    else
        ok "no había paquetes redundantes, intel-ucode ni -debug instalados"
    fi

    # Paquetes huérfanos
    mapfile -t HUERFANOS < <(pacman -Qtdq 2>/dev/null || true)
    if [ "${#HUERFANOS[@]}" -gt 0 ]; then
        run sudo pacman -Rns --noconfirm "${HUERFANOS[@]}" && ok "huérfanos eliminados: ${HUERFANOS[*]}"
    else
        ok "no hay paquetes huérfanos"
    fi

    # Retirar restos del antiguo respaldo USB/restic a nivel sistema
    RESTOS_USB=(
        /etc/systemd/system/respaldo.timer
        /etc/systemd/system/respaldo.service
        /etc/udev/rules.d/90-respaldo.rules
        /usr/local/bin/respaldo
    )
    HAY_RESTOS=0
    for f in "${RESTOS_USB[@]}"; do
        [ -e "$f" ] || [ -L "$f" ] && HAY_RESTOS=1
    done
    if [ "$HAY_RESTOS" = 1 ]; then
        run sudo systemctl disable --now respaldo.timer 2>/dev/null || true
        run sudo rm -f "${RESTOS_USB[@]}"
        run sudo udevadm control --reload 2>/dev/null || true
        run sudo systemctl daemon-reload
        ok "restos del antiguo respaldo USB/restic retirados"
    else
        ok "sin restos del antiguo respaldo USB/restic en sistema"
    fi

    mapfile -t HUERFANOS < <(pacman -Qdtq 2>/dev/null || true)
    if [ "${#HUERFANOS[@]}" -gt 0 ]; then
        aviso "Huérfanos detectados (revisa antes de quitar, ej. go/pnpm pueden ser útiles): ${HUERFANOS[*]}"
    fi
    if command -v paccache >/dev/null 2>&1; then
        run sudo paccache -rk1 && run sudo paccache -ruk0 && ok "caché de pacman limpia"
    fi
    run sudo journalctl --vacuum-size=100M && ok "journald compactado (≤100M)"
    if ls /var/lib/systemd/coredump/*hyprpolkitagent* >/dev/null 2>&1; then
        run sudo rm -f /var/lib/systemd/coredump/*hyprpolkitagent* && ok "coredumps antiguos de hyprpolkitagent eliminados"
    fi
else
    paso "9. Limpieza quirúrgica (omitida)"
    echo "  Ejecuta con --limpiar para quitar huérfanos, intel-ucode, ryzen_smu/ryzenadj, restos USB, caché y coredumps."
fi

# Regenerar GRUB una sola vez si cambió cualquier parámetro o se quitó intel-ucode
if [ "$GRUB_CAMBIO" = 1 ]; then
    run sudo grub-mkconfig -o /boot/grub/grub.cfg && ok "GRUB regenerado (linux principal + AMD + AppArmor + hibernación)"
else
    ok "GRUB ya actualizado"
fi

paso "Listo"
if [ "$SIMULAR" = 1 ]; then
    echo "  Esto fue una simulación. Para aplicar todo:"
    echo "    ~/dotfiles/instalar/optimizar-sistema.sh --limpiar"
else
    echo "  Reinicia para aplicar kernel 7.x, AppArmor, sched-ext (scx_lavd), hibernación y límites nofile."
    echo "  Luego comprueba con:  ~/.config/hypr/scripts/orion-bench.sh"
fi
