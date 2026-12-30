#!/usr/bin/env bash
# Instala las copias de seguridad automáticas hacia GitHub (git commit + push).
# Se ejecuta como usuario normal, SIN sudo.
#   ~/dotfiles/respaldo/instalar.sh
#
# Qué deja listo:
#   ~/.local/bin/respaldo                      symlink a ~/dotfiles/respaldo/respaldo.sh
#   ~/.config/systemd/user/respaldo.service    unidad de usuario (vía stow o enlace directo)
#   ~/.config/systemd/user/respaldo.timer      revisa cada 6 h y al iniciar sesión
set -euo pipefail

[ "$EUID" -ne 0 ] || { echo "Ejecútalo SIN sudo (es un respaldo de usuario hacia GitHub)." >&2; exit 1; }

DIR=$(cd "$(dirname "$0")" && pwd)
DOT=$(cd "$DIR/.." && pwd)
BIN_DIR="$HOME/.local/bin"
USER_UNIT_DIR="$HOME/.config/systemd/user"

chmod +x "$DIR/respaldo.sh"
mkdir -p "$BIN_DIR" "$USER_UNIT_DIR" "${XDG_STATE_HOME:-$HOME/.local/state}/respaldo"

ln -sfn "$DIR/respaldo.sh" "$BIN_DIR/respaldo"

# Respeta symlinks gestionados por `stow servicios`; solo enlaza si no existen o apuntan a otro lugar
for unidad in respaldo.service respaldo.timer; do
    dst="$USER_UNIT_DIR/$unidad"
    src_stow="$DOT/servicios/.config/systemd/user/$unidad"
    src="$DIR/$unidad"
    if [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$(readlink -f "$src_stow")" ]; then
        continue
    elif [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$(readlink -f "$src")" ]; then
        continue
    elif [ ! -e "$dst" ] && [ ! -L "$dst" ]; then
        if [ -f "$src_stow" ]; then
            ln -sfn "$src_stow" "$dst"
        else
            ln -sfn "$src" "$dst"
        fi
    else
        echo "  ! $dst ya existe y no coincide con dotfiles; se mantiene sin sobrescribir."
    fi
done

systemctl --user daemon-reload
systemctl --user enable --now respaldo.timer

# Aviso si quedan restos del antiguo respaldo USB/restic de sistema
if [ -e /etc/systemd/system/respaldo.timer ] || [ -e /etc/systemd/system/respaldo.service ] \
   || [ -e /etc/udev/rules.d/90-respaldo.rules ] || [ -e /usr/local/bin/respaldo ]; then
    echo "  ! Se detectaron restos del antiguo respaldo USB/restic en /etc o /usr/local/bin."
    echo "    Ejecuta '~/dotfiles/instalar/optimizar-sistema.sh --limpiar' para retirarlos."
fi

echo "Listo. Respaldo automático a GitHub activo."
echo "  Subir ahora:  respaldo ahora   ·   estado: respaldo estado   ·   comprobar: respaldo comprobar"
