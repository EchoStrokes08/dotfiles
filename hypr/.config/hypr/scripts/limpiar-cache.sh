#!/usr/bin/env bash
# limpiar-cache.sh: limpieza segura y periódica de cachés de usuario para ORION (sin sudo).
# NO toca ~/.local/state, ~/.config, mesa_shader_cache ni sesiones de navegador.
#
#   limpiar-cache.sh            limpia cachés viejas y runtimes Flatpak sin usar
#   limpiar-cache.sh --simular  muestra qué se borraría sin tocar nada
set -uo pipefail

SIMULAR=0
[ "${1:-}" = "--simular" ] && SIMULAR=1

CACHE="${XDG_CACHE_HOME:-$HOME/.cache}"

tam_cache() {
    du -sh "$CACHE" 2>/dev/null | awk '{print $1}' || echo "?"
}

ANTES=$(tam_cache)
echo "Caché antes: $ANTES"

borrar_find() {
    local desc=$1; shift
    if [ "$SIMULAR" = 1 ]; then
        local n
        n=$(find "$@" 2>/dev/null | wc -l)
        echo "  [simular] $desc: $n elementos"
    else
        find "$@" -delete 2>/dev/null || true
        echo "  ✓ $desc"
    fi
}

# 1. yay: artefactos de compilación viejos (> 7 días), preservando metadatos y completion.cache
if [ -d "$CACHE/yay" ]; then
    if [ "$SIMULAR" = 1 ]; then
        n=$(find "$CACHE/yay" -mindepth 2 \( -name "*.pkg.tar.*" -o -name "*.tar.*" -o -name "*.deb" \) -mtime +7 2>/dev/null | wc -l)
        echo "  [simular] yay paquetes/fuentes >7d: $n archivos"
    else
        find "$CACHE/yay" -mindepth 2 \( -name "*.pkg.tar.*" -o -name "*.tar.*" -o -name "*.deb" \) -mtime +7 -delete 2>/dev/null || true
        find "$CACHE/yay" -mindepth 2 -maxdepth 3 -type d \( -name src -o -name pkg \) -mtime +7 -exec rm -rf {} + 2>/dev/null || true
        echo "  ✓ yay: artefactos viejos (>7 días) limpiados"
    fi
fi

# 2. Miniaturas caducadas (> 30 días)
[ -d "$CACHE/thumbnails" ] && borrar_find "miniaturas >30 días" "$CACHE/thumbnails" -type f -mtime +30

# 3. Caché de compilación Go (> 14 días, o limpia si supera 100 MiB)
if [ -d "$CACHE/go-build" ]; then
    go_mb=$(du -sm "$CACHE/go-build" 2>/dev/null | awk '{print $1}')
    go_mb=${go_mb:-0}
    if [ "$go_mb" -gt 100 ] && command -v go >/dev/null 2>&1; then
        if [ "$SIMULAR" = 1 ]; then
            echo "  [simular] go clean -cache (go-build=${go_mb} MiB)"
        else
            go clean -cache 2>/dev/null && echo "  ✓ go-build limpiado (${go_mb} MiB)"
        fi
    else
        borrar_find "go-build >14 días" "$CACHE/go-build" -type f -mtime +14
    fi
fi

# 4. Restos de KDE (migración previa)
for patron in "$CACHE"/kwinsession.kcache "$CACHE"/krunner* "$CACHE"/plasma*; do
    [ -e "$patron" ] || continue
    if [ "$SIMULAR" = 1 ]; then
        echo "  [simular] borrar resto KDE: $patron"
    else
        rm -rf "$patron" && echo "  ✓ eliminado resto KDE: $(basename "$patron")"
    fi
done

# 5. Runtimes Flatpak sin usar (nivel usuario)
if command -v flatpak >/dev/null 2>&1; then
    if [ "$SIMULAR" = 1 ]; then
        echo "  [simular] flatpak uninstall --user --unused -y --noninteractive"
    else
        flatpak uninstall --user --unused -y --noninteractive >/dev/null 2>&1 || true
        echo "  ✓ runtimes Flatpak de usuario revisados"
    fi
fi

DESPUES=$(tam_cache)
echo "Caché después: $DESPUES"
