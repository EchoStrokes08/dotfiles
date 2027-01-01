#!/usr/bin/env bash
# respaldo: copias de seguridad automáticas de ORION en GitHub (git commit + push).
#
#   respaldo                 respalda si hay cambios pendientes o si pasaron > 20 h (lo usa el timer)
#   respaldo ahora [mensaje] actualiza listas, hace commit y push ahora mismo
#   respaldo estado          última copia, rama, cambios pendientes y commits sin subir
#   respaldo lista           últimos 15 commits de respaldo
#   respaldo comprobar       verifica la integridad local (git fsck) y la conexión al remoto
#
# Configuración: ~/dotfiles (o $ORION_DOTFILES) · estado: ~/.local/state/respaldo
# Se instala con ~/dotfiles/respaldo/instalar.sh (sin sudo).
set -uo pipefail

REPO="${ORION_DOTFILES:-$HOME/dotfiles}"
ESTADO="${XDG_STATE_HOME:-$HOME/.local/state}/respaldo"
LOCK="${XDG_RUNTIME_DIR:-/tmp}/orion-respaldo.lock"
MAX_BYTES=26214400   # 25 MiB: protege el repo de archivos grandes accidentales
mkdir -p "$ESTADO"

# Aviso en el escritorio (si hay notificación disponible) y siempre por consola
avisar() {
    if command -v notify-send >/dev/null 2>&1; then
        notify-send -a "ORION" "$1" "$2" 2>/dev/null || true
    fi
    echo "$1: $2"
}

ultima() { cat "$ESTADO/ultima" 2>/dev/null || echo 0; }
hace() {
    local u s
    u=$(ultima)
    [ "$u" = 0 ] && { echo "nunca"; return; }
    s=$(( $(date +%s) - u ))
    if [ "$s" -lt 7200 ]; then
        echo "hace $((s / 60)) min"
    elif [ "$s" -lt 172800 ]; then
        echo "hace $((s / 3600)) h"
    else
        echo "hace $((s / 86400)) días"
    fi
}

verificar_repo() {
    if [ ! -d "$REPO/.git" ]; then
        echo "No se encontró un repositorio Git en $REPO." >&2
        return 1
    fi
}

rama_actual() {
    git -C "$REPO" symbolic-ref --short HEAD 2>/dev/null || git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo "HEAD"
}

upstream_actual() {
    git -C "$REPO" rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true
}

cambios_locales() {
    git -C "$REPO" status --porcelain 2>/dev/null | wc -l
}

commits_sin_subir() {
    local up
    up=$(upstream_actual)
    if [ -n "$up" ]; then
        git -C "$REPO" rev-list --count "${up}..HEAD" 2>/dev/null || echo 0
    else
        echo 0
    fi
}

hay_remoto() {
    timeout 10 git -C "$REPO" ls-remote --exit-code origin HEAD >/dev/null 2>&1
}

actualizar_inventario() {
    if [ -x "$REPO/instalar/actualizar-listas.sh" ]; then
        "$REPO/instalar/actualizar-listas.sh" >/dev/null 2>>"$ESTADO/errores.log" || true
    fi
    if command -v systemctl >/dev/null 2>&1 && [ -d "$REPO/instalar" ]; then
        local tmp
        tmp=$(mktemp)
        {
            echo "# Unidades systemd habilitadas (generado por respaldo.sh)"
            echo "[sistema]"
            systemctl list-unit-files --state=enabled --no-legend --plain 2>/dev/null | awk '{print $1}' | sort -u
            echo ""
            echo "[usuario]"
            systemctl --user list-unit-files --state=enabled --no-legend --plain 2>/dev/null | awk '{print $1}' | sort -u
        } > "$tmp"
        if ! cmp -s "$tmp" "$REPO/instalar/servicios-activos.txt" 2>/dev/null; then
            mv "$tmp" "$REPO/instalar/servicios-activos.txt"
        else
            rm -f "$tmp"
        fi
    fi
}

recordatorio() {
    local hoy
    hoy=$(date +%F)
    if [ $(( $(date +%s) - $(ultima) )) -gt $((7 * 86400)) ] && [ "$(cat "$ESTADO/aviso" 2>/dev/null)" != "$hoy" ]; then
        avisar "Copia de seguridad" "Última copia: $(hace). Revisa tu conexión para subir cambios a GitHub."
        echo "$hoy" > "$ESTADO/aviso"
    fi
}

verificar_secretos() {
    local rel full tam
    local patron_clave='-----BEGIN [A-Z ]*PRIVATE KEY-----|ghp_[A-Za-z0-9]{30,}|github_pat_[A-Za-z0-9_]{30,}|AIza[0-9A-Za-z_-]{35}|gsk_[A-Za-z0-9]{30,}|nvapi-[A-Za-z0-9_-]{30,}|sk-[A-Za-z0-9]{32,}'
    while IFS= read -r -d '' rel; do
        case "$rel" in
            .env|*/.env|*.env|*.pem|*.key|*/id_rsa|*/id_ed25519|id_rsa|id_ed25519|*claves/*|*calendario/url)
                git -C "$REPO" reset >/dev/null 2>&1 || true
                echo "Nombre de archivo sensible bloqueado: $rel" >> "$ESTADO/errores.log"
                avisar "Copia de seguridad bloqueada" "Archivo sensible detectado: $rel"
                return 1 ;;
            respaldo/respaldo.sh|tests/*)
                continue ;;
        esac
        full="$REPO/$rel"
        [ -f "$full" ] || continue
        tam=$(stat -c%s "$full" 2>/dev/null || echo 0)
        [ "$tam" -le 1048576 ] || continue
        if grep -Iq . -- "$full" 2>/dev/null && grep -qE -e "$patron_clave" -- "$full" 2>/dev/null; then
            git -C "$REPO" reset >/dev/null 2>&1 || true
            echo "Posible secreto detectado en: $rel" >> "$ESTADO/errores.log"
            avisar "Copia de seguridad bloqueada" "Posible secreto detectado en: $rel"
            return 1
        fi
    done < <(git -C "$REPO" diff --cached --name-only -z)
    return 0
}

copiar() {
    local mensaje_custom="${1:-}"
    verificar_repo || exit 1

    exec 9>"$LOCK"
    if ! flock -n 9; then
        echo "Ya hay un respaldo en curso."
        exit 0
    fi

    : > "$ESTADO/errores.log"
    actualizar_inventario

    local archivos_nuevos=0 hizo_commit=0
    if [ -n "$(git -C "$REPO" status --porcelain)" ]; then
        git -C "$REPO" add -A || {
            avisar "Copia de seguridad FALLÓ" "No se pudieron preparar los cambios con git add."
            exit 1
        }

        # Guardia de tamaño: evita subir binarios/capturas grandes por accidente
        local rel full tam
        while IFS= read -r -d '' rel; do
            full="$REPO/$rel"
            if [ -f "$full" ]; then
                tam=$(stat -c%s "$full" 2>/dev/null || echo 0)
                if [ "$tam" -gt "$MAX_BYTES" ]; then
                    git -C "$REPO" reset >/dev/null 2>&1 || true
                    local mb=$(( tam / 1048576 ))
                    echo "Archivo demasiado grande (${mb} MiB > 25 MiB): $rel" >> "$ESTADO/errores.log"
                    avisar "Copia de seguridad pausada" "Archivo >25 MiB detectado: $rel (${mb} MiB). Añádelo a .gitignore."
                    exit 1
                fi
            fi
        done < <(git -C "$REPO" diff --cached --name-only -z)

        # Guardia anti-secretos: evita subir claves o tokens a GitHub
        verificar_secretos || exit 1

        archivos_nuevos=$(git -C "$REPO" diff --cached --name-only | wc -l)
        if [ "$archivos_nuevos" -gt 0 ]; then
            local msg
            if [ -n "$mensaje_custom" ]; then
                msg="$mensaje_custom"
            else
                msg="respaldo automático: $(date '+%Y-%m-%d %H:%M') (${archivos_nuevos} archivos)"
            fi
            if ! git -C "$REPO" commit -m "$msg" >>"$ESTADO/errores.log" 2>&1; then
                avisar "Copia de seguridad FALLÓ" "$(tail -n1 "$ESTADO/errores.log")"
                exit 1
            fi
            hizo_commit=1
        fi
    fi

    local pendientes push_out
    pendientes=$(commits_sin_subir)
    if [ "$pendientes" -gt 0 ] || [ "$hizo_commit" -eq 1 ] || [ -z "$(upstream_actual)" ]; then
        local rama
        rama=$(rama_actual)
        if ! push_out=$(git -C "$REPO" push origin "$rama" 2>&1); then
            if grep -qE "non-fast-forward|fetch first|rejected" <<<"$push_out"; then
                echo "Remoto adelantado; reintentando con pull --rebase --autostash..." >>"$ESTADO/errores.log"
                if ! git -C "$REPO" pull --rebase --autostash origin "$rama" >>"$ESTADO/errores.log" 2>&1 \
                   || ! push_out=$(git -C "$REPO" push origin "$rama" 2>&1); then
                    printf '%s\n' "$push_out" >>"$ESTADO/errores.log"
                    avisar "Copia de seguridad FALLÓ" "Commit guardado en local, pero falló git push. Ver $ESTADO/errores.log"
                    exit 1
                fi
            else
                printf '%s\n' "$push_out" >>"$ESTADO/errores.log"
                avisar "Copia de seguridad FALLÓ" "Commit guardado en local, pero falló git push. Ver $ESTADO/errores.log"
                exit 1
            fi
        fi
    fi

    local ahora_ts hash_corto
    ahora_ts=$(date +%s)
    hash_corto=$(git -C "$REPO" rev-parse --short HEAD 2>/dev/null || echo "?")
    echo "$ahora_ts" > "$ESTADO/ultima"
    echo "$hash_corto $(date -Iseconds)" > "$ESTADO/ultimo-commit"

    if [ "$hizo_commit" -eq 1 ]; then
        avisar "Copia de seguridad hecha" "${archivos_nuevos} archivos subidos a GitHub (${hash_corto})."
    elif [ "$pendientes" -gt 0 ]; then
        avisar "Copia de seguridad hecha" "${pendientes} commits pendientes subidos a GitHub (${hash_corto})."
    else
        echo "Copia de seguridad al día: sin cambios nuevos (${hash_corto})."
    fi
    return 0
}

modo="${1:-auto}"
shift || true

case "$modo" in
    auto)
        verificar_repo || exit 1
        camb=$(cambios_locales)
        pend=$(commits_sin_subir)
        if [ "$camb" -eq 0 ] && [ "$pend" -eq 0 ] && [ $(( $(date +%s) - $(ultima) )) -lt $((20 * 3600)) ]; then
            echo "Última copia $(hace) y sin cambios locales: nada que hacer."
            exit 0
        fi
        if ! hay_remoto; then
            recordatorio
            echo "Sin conexión con origin (GitHub). Se reintentará en el próximo ciclo."
            exit 0
        fi
        copiar ;;
    ahora)
        copiar "${*:-}" ;;
    estado)
        verificar_repo || exit 1
        rama=$(rama_actual)
        remoto=$(git -C "$REPO" remote get-url origin 2>/dev/null || echo "sin remoto")
        ult=$(git -C "$REPO" log -1 --format="%h %s (%cr)" 2>/dev/null || echo "sin commits")
        camb=$(cambios_locales)
        pend=$(commits_sin_subir)
        echo "Última copia:       $(hace)"
        echo "Repositorio:        $REPO ($rama)"
        echo "Remoto:             $remoto"
        echo "Último commit:      $ult"
        echo "Cambios locales:    $camb"
        echo "Commits sin subir:  $pend" ;;
    lista)
        verificar_repo || exit 1
        git -C "$REPO" log -n 15 --oneline --decorate ;;
    comprobar)
        verificar_repo || exit 1
        echo "Comprobando integridad local (git fsck)..."
        git -C "$REPO" fsck --no-progress || exit 1
        echo "Comprobando conexión con GitHub (origin)..."
        if hay_remoto; then
            echo "Conexión OK."
        else
            echo "No se pudo contactar con origin." >&2
            exit 1
        fi ;;
    *)
        sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
        exit 1 ;;
esac
