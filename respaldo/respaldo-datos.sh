#!/usr/bin/env bash
# respaldo-datos.sh: copia cifrada 3-2-1 de datos personales con Restic.
# Configuración: ~/.config/respaldo-datos.env con RESTIC_REPOSITORY y RESTIC_PASSWORD_FILE.
#   respaldo-datos iniciar     inicializa el repositorio cifrado
#   respaldo-datos backup      ejecuta copia y aplica retención (7 diarios, 4 semanales, 6 mensuales)
#   respaldo-datos estado      muestra los últimos snapshots
set -euo pipefail

CONF="${XDG_CONFIG_HOME:-$HOME/.config}/respaldo-datos.env"
if [ -r "$CONF" ]; then
    # shellcheck source=/dev/null
    source "$CONF"
fi

if ! command -v restic >/dev/null 2>&1; then
    echo "restic no está instalado. Ejecuta ~/dotfiles/instalar/respaldo-sistema.sh" >&2
    exit 1
fi

if [ -z "${RESTIC_REPOSITORY:-}" ] || [ -z "${RESTIC_PASSWORD_FILE:-}" ]; then
    cat >&2 <<EOF
Falta configurar $CONF con:
  RESTIC_REPOSITORY="/ruta/o/s3/o/rclone:mi-backup"
  RESTIC_PASSWORD_FILE="$HOME/.local/share/brujula/claves/restic"
EOF
    exit 1
fi

export RESTIC_REPOSITORY RESTIC_PASSWORD_FILE

RUTAS=()
for p in \
    "$HOME/Documents" \
    "$HOME/proyectos" \
    "$HOME/Projects" \
    "$HOME/.local/state/brujula" \
    "$HOME/.local/state/mesa-trabajo" \
    "$HOME/.local/share/brujula/claves" \
    "$HOME/.config/calendario"; do
    [ -e "$p" ] && RUTAS+=("$p")
done

case "${1:-backup}" in
    iniciar)
        restic init ;;
    backup)
        restic backup "${RUTAS[@]}" --exclude '**/__pycache__' --exclude '**/node_modules' --tag orion-datos
        restic forget --keep-daily 7 --keep-weekly 4 --keep-monthly 6 --prune ;;
    estado)
        restic snapshots --last ;;
    *)
        echo "Uso: respaldo-datos iniciar|backup|estado" >&2
        exit 2 ;;
esac
