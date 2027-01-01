#!/usr/bin/env bash
# OCR: seleccionas una zona de la pantalla y su TEXTO queda copiado (SUPER+SHIFT+X o menú de capturas).
# Sirve para PDFs escaneados, vídeos, fotos de la pizarra, imágenes con texto… Funciona sin internet.
#   ocr.sh                     → español + inglés (selección interactiva)
#   ocr.sh eng                 → otro idioma de tesseract (tesseract --list-langs)
#   ocr.sh archivo RUTA [IDI]  → extraer texto directamente de una imagen guardada (CapaCaptura)
# Truco: la zona se captura al doble de resolución (grim -s 2): tesseract acierta mucho más con letra grande.
if [ "${1:-}" = "archivo" ]; then
    ARCHIVO=${2:-}
    IDIOMAS=${3:-spa+eng}
    [ -f "$ARCHIVO" ] || { notify-send -a OCR -u low "Imagen no encontrada" "$ARCHIVO"; exit 1; }
    texto=$(tesseract "$ARCHIVO" stdout -l "$IDIOMAS" 2>/dev/null \
            | sed -e 's/[[:space:]]*$//' | cat -s | sed -e '/./,$!d')
else
    IDIOMAS=${1:-spa+eng}
    geo=$(slurp -b 0e141988 -c 36a3d9ff -w 2) || exit 0     # borde azul: se distingue de una captura normal
    texto=$(grim -s 2 -g "$geo" - | tesseract stdin stdout -l "$IDIOMAS" 2>/dev/null \
            | sed -e 's/[[:space:]]*$//' | cat -s | sed -e '/./,$!d')   # sin espacios al final ni líneas vacías de más
fi

if [ -z "${texto//[[:space:]]/}" ]; then
    qs ipc call osd mensaje "No encontré texto en la imagen" f0EF1 >/dev/null 2>&1 || \
        notify-send -a OCR -u low "No encontré texto" "Prueba con una zona más grande o con más contraste"
    exit 1
fi
printf '%s' "$texto" | wl-copy
palabras=$(wc -w <<<"$texto")
qs ipc call osd mensaje "OCR copiado ($palabras palabras)" f0EF1 >/dev/null 2>&1 || true
notify-send -a OCR "Texto copiado ($palabras palabras)" "$(head -c 220 <<<"$texto")$( [ ${#texto} -gt 220 ] && echo '…')"
