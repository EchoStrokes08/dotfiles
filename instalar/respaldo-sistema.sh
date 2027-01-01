#!/usr/bin/env bash
# respaldo-sistema.sh: snapshots de sistema en ext4 (Timeshift rsync + pacman hook)
# y soporte para copias cifradas de datos personales con Restic.
#
#   ~/dotfiles/instalar/respaldo-sistema.sh --simular
#   ~/dotfiles/instalar/respaldo-sistema.sh
set -uo pipefail

SIMULAR=0
for arg in "$@"; do
    case "$arg" in
        --simular) SIMULAR=1 ;;
        -h|--help) sed -n '2,6p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        *) echo "Opción desconocida: $arg (usa --simular)" >&2; exit 2 ;;
    esac
done

B=$'\e[1m'; NAR=$'\e[38;2;245;158;45m'; VER=$'\e[38;2;169;207;84m'; AMA=$'\e[38;2;236;197;79m'; ROJ=$'\e[38;2;255;85;92m'; R=$'\e[0m'
paso()  { printf '\n%s==> %s%s\n' "$NAR$B" "$*" "$R"; }
ok()    { printf '%s  ✓ %s%s\n' "$VER" "$*" "$R"; }
aviso() { printf '%s  ! %s%s\n' "$AMA" "$*" "$R"; }
err()   { printf '%s  ✗ %s%s\n' "$ROJ" "$*" "$R"; }
run()   { if [ "$SIMULAR" = 1 ]; then printf '  %s[simular]%s %s\n' "$B" "$R" "$*"; return 0; fi; "$@"; }

[ "$EUID" -ne 0 ] || { err "Ejecútalo SIN sudo (lo pedirá cuando haga falta)."; exit 1; }
[ "$SIMULAR" = 1 ] || sudo -v || exit 1

escribir() {
    local dst=$1 modo=${2:-644} tmp
    tmp=$(mktemp); cat > "$tmp"
    if cmp -s "$tmp" "$dst" 2>/dev/null; then ok "$dst ya estaba bien"; rm -f "$tmp"; return 0; fi
    if [ "$SIMULAR" = 1 ]; then
        printf '  %s[simular]%s escribir %s (modo %s):\n' "$B" "$R" "$dst" "$modo"
        sed 's/^/      /' "$tmp"; rm -f "$tmp"; return 0
    fi
    sudo install -Dm"$modo" "$tmp" "$dst" && rm -f "$tmp" && ok "escrito $dst"
}

FS_RAIZ=$(findmnt -no FSTYPE / 2>/dev/null || echo "ext4")

paso "1. Paquetes de resiliencia (timeshift + restic)"
PAQ=()
for p in timeshift restic; do
    pacman -Qq "$p" >/dev/null 2>&1 || PAQ+=("$p")
done
if [ "${#PAQ[@]}" -gt 0 ]; then
    run sudo pacman -S --needed --noconfirm "${PAQ[@]}" && ok "instalados: ${PAQ[*]}"
else
    ok "timeshift y restic ya instalados"
fi

paso "2. Hook de pacman para snapshots automáticos ($FS_RAIZ)"
if [ "$FS_RAIZ" = "ext4" ]; then
    escribir /etc/pacman.d/hooks/00-timeshift-autosnap.hook <<'EOF'
# Crea un snapshot Timeshift (rsync) antes de actualizar paquetes críticos en ext4.
# Gestionado desde ~/dotfiles/instalar/respaldo-sistema.sh
[Trigger]
Operation = Upgrade
Operation = Install
Operation = Remove
Type = Package
Target = linux
Target = linux-lts
Target = systemd
Target = mesa
Target = hyprland
Target = quickshell
Target = glibc

[Action]
Description = Snapshot preventivo de sistema (Timeshift)...
Depends = timeshift
When = PreTransaction
Exec = /bin/sh -c 'if [ -f /etc/timeshift/timeshift.json ]; then /usr/bin/timeshift --create --comments "pacman-pre" --tags O --scripted >/dev/null 2>&1 || true; else echo "Timeshift aún no configurado (abre timeshift-gtk una vez)."; fi'
EOF
    aviso "Para activar los snapshots automáticos, ejecuta una vez 'sudo timeshift-gtk' (modo RSYNC) o configura /etc/timeshift/timeshift.json."
else
    ok "raíz $FS_RAIZ: snapshots gestionados con snapper"
fi

paso "3. Copia cifrada de datos personales (Restic)"
if [ -x "$HOME/dotfiles/respaldo/respaldo-datos.sh" ]; then
    if [ -L "$HOME/.local/bin/respaldo-datos" ] || [ -e "$HOME/.local/bin/respaldo-datos" ]; then
        ok "~/.local/bin/respaldo-datos ya existe"
    else
        run ln -s "$HOME/dotfiles/respaldo/respaldo-datos.sh" "$HOME/.local/bin/respaldo-datos" && ok "enlazado ~/.local/bin/respaldo-datos"
    fi
fi
aviso "Define RESTIC_REPOSITORY y RESTIC_PASSWORD_FILE en ~/.config/respaldo-datos.env para activar backups cifrados 3-2-1."
