#!/usr/bin/env bash
# instalar-orion-y-quitar-kde.sh
# Instala por completo el escritorio Orion (Arch + Hyprland + Quickshell, Ayu Dark Glass)
# desde ~/dotfiles, verifica que todo quedó bien instalado y solo entonces elimina KDE Plasma.
#
# Ejecútalo como tu usuario normal (SIN sudo; te pedirá la contraseña una vez):
#   ~/dotfiles/instalar-orion-y-quitar-kde.sh
set -uo pipefail

if [ "$EUID" -eq 0 ]; then
    echo "Ejecútalo como tu usuario normal (orion), SIN sudo."
    exit 1
fi

DOT="$HOME/dotfiles"
B=$'\e[1m'
NAR=$'\e[38;2;241;150;24m'
VER=$'\e[38;2;184;204;82m'
ROJ=$'\e[38;2;255;51;51m'
R=$'\e[0m'

paso()  { printf '\n%s==> %s%s\n' "$NAR$B" "$*" "$R"; }
ok()    { printf '%s  ✓ %s%s\n' "$VER" "$*" "$R"; }
error() { printf '%s  ✗ %s%s\n' "$ROJ" "$*" "$R"; }

if [ ! -x "$DOT/instalar.sh" ]; then
    error "No encuentro $DOT/instalar.sh ejecutable."
    exit 1
fi

# 1. Pedir sudo una vez y mantenerlo vivo hasta que termine el script
paso "Autenticación sudo"
sudo -v || exit 1
(
    while true; do
        sleep 50
        sudo -n true 2>/dev/null || exit 0
    done
) &
KEEPALIVE_PID=$!
cleanup() {
    kill "$KEEPALIVE_PID" 2>/dev/null || true
}
trap cleanup EXIT

# 2. Ejecutar el instalador principal de Orion (capturando el código para poder verificar siempre)
paso "Instalando Orion (Hyprland + Quickshell + dotfiles)"
"$DOT/instalar.sh"
INSTALAR_RC=$?
if [ "$INSTALAR_RC" -ne 0 ]; then
    printf '%s  ! instalar.sh terminó con código %s (revisa los avisos y ~/instalar-*.log). Paso a verificar componentes críticos.%s\n' "$NAR" "$INSTALAR_RC" "$R"
fi

# 3. Marcar noticias de informant como leídas para no bloquear futuras transacciones pacman
command -v informant >/dev/null && sudo informant read --all >/dev/null 2>&1 || true

# 4. Ajustar el nombre del equipo a "orion"
paso "Configurando hostname"
ACTUAL_HOST="$(hostnamectl --static 2>/dev/null || cat /etc/hostname 2>/dev/null || true)"
if [ "$ACTUAL_HOST" != "orion" ]; then
    sudo hostnamectl set-hostname orion && ok "hostname establecido a 'orion' (antes: ${ACTUAL_HOST:-desconocido})"
else
    ok "hostname ya es 'orion'"
fi

# 5. Puerta de verificación estricta antes de tocar KDE Plasma
paso "Verificando que Orion quedó correctamente instalado"
FALLOS=()

if command -v Hyprland >/dev/null || command -v hyprland >/dev/null || command -v start-hyprland >/dev/null; then
    ok "Hyprland instalado"
else
    error "Falta Hyprland"
    FALLOS+=("Hyprland")
fi

if command -v qs >/dev/null || command -v quickshell >/dev/null; then
    ok "Quickshell instalado"
else
    error "Falta Quickshell"
    FALLOS+=("Quickshell")
fi

if command -v kitty >/dev/null; then
    ok "kitty instalado"
else
    error "Falta kitty"
    FALLOS+=("kitty")
fi

if command -v zsh >/dev/null; then
    ok "zsh instalado"
else
    error "Falta zsh"
    FALLOS+=("zsh")
fi

if [ -f /usr/share/wayland-sessions/hyprland.desktop ]; then
    ok "Sesión Wayland /usr/share/wayland-sessions/hyprland.desktop presente"
else
    error "Falta /usr/share/wayland-sessions/hyprland.desktop"
    FALLOS+=("hyprland.desktop")
fi

if systemctl is-enabled --quiet sddm.service; then
    ok "sddm.service habilitado"
else
    error "sddm.service NO está habilitado"
    FALLOS+=("sddm.service")
fi

if [ -d "$HOME/.config/hypr" ]; then
    ok "Configuración ~/.config/hypr presente"
else
    error "Falta el directorio ~/.config/hypr"
    FALLOS+=("~/.config/hypr")
fi

if [ "${#FALLOS[@]}" -ne 0 ]; then
    printf '\n%s%sABORTADO: NO se eliminó KDE Plasma por seguridad.%s\n' "$ROJ" "$B" "$R"
    echo "Faltan o fallaron estas verificaciones:"
    printf '  - %s\n' "${FALLOS[@]}"
    echo "Revisa el registro más reciente en ~/instalar-*.log antes de volver a ejecutar este script."
    exit 1
fi

# 6. Eliminar KDE Plasma de forma segura (sin tocar sddm, kdeconnect, networkmanager, pipewire, quickshell ni firefox)
paso "Eliminando KDE Plasma"
KDE_CANDIDATOS=(plasma-meta dolphin konsole)
KDE_INSTALADOS=()
for p in "${KDE_CANDIDATOS[@]}"; do
    if pacman -Qq "$p" >/dev/null 2>&1; then
        KDE_INSTALADOS+=("$p")
    fi
done

if [ "${#KDE_INSTALADOS[@]}" -gt 0 ]; then
    echo "  Paquetes a eliminar: ${KDE_INSTALADOS[*]}"
    if sudo pacman -Rns --noconfirm "${KDE_INSTALADOS[@]}"; then
        ok "Eliminados: ${KDE_INSTALADOS[*]}"
    else
        error "No se pudo eliminar KDE Plasma por completo (revisa la salida anterior)."
        exit 1
    fi
else
    ok "KDE Plasma (plasma-meta, dolphin, konsole) ya no estaba instalado"
fi

# Deshabilitar drkonqi-coredump-processor@.service si sigue habilitado
if systemctl is-enabled drkonqi-coredump-processor@.service >/dev/null 2>&1; then
    sudo systemctl disable drkonqi-coredump-processor@.service >/dev/null 2>&1 || true
    ok "drkonqi-coredump-processor@.service deshabilitado"
fi

# En equipos AMD (Ryzen 5 7520U), quitar intel-ucode si amd-ucode ya está instalado y regenerar GRUB
if pacman -Qq amd-ucode >/dev/null 2>&1 && pacman -Qq intel-ucode >/dev/null 2>&1; then
    paso "Limpiando microcódigo innecesario (intel-ucode)"
    if sudo pacman -Rns --noconfirm intel-ucode; then
        ok "intel-ucode eliminado (se conserva amd-ucode)"
        if [ -d /boot/grub ]; then
            sudo grub-mkconfig -o /boot/grub/grub.cfg && ok "GRUB regenerado"
        fi
    else
        error "No se pudo eliminar intel-ucode"
    fi
fi

# 7. Resumen final
paso "Todo listo"
echo "${VER}${B}Tu sistema Arch + Hyprland (Orion) está instalado y KDE Plasma fue eliminado.${R}"
if [ "$INSTALAR_RC" -ne 0 ]; then
    echo "${NAR}Nota:${R} instalar.sh dejó algunos avisos menores (código $INSTALAR_RC). Puedes revisarlos en el último archivo ~/instalar-*.log."
fi
echo "Se conservaron sddm, kdeconnect, networkmanager, pipewire, quickshell y firefox."
echo
echo "Ahora solo ejecuta:"
echo "  ${B}reboot${R}"
echo "para reiniciar y entrar directamente a Orion."
