#!/usr/bin/env bash
# Selector de foto de perfil (~/.face) para PantallaBloqueo.qml y SDDM.
#   avatar.sh elegir         abre selector de imagen nativo
#   avatar.sh poner <ruta>   recorta y centra la imagen a 512x512 PNG en ~/.face
#   avatar.sh quitar         elimina ~/.face
set -uo pipefail

DESTINO="$HOME/.face"

elegir_archivo() {
    python3 - <<'PY' 2>/dev/null
import sys
try:
    import gi
    gi.require_version("Gtk", "3.0")
    from gi.repository import Gtk
    dlg = Gtk.FileChooserNative.new(
        "Elige tu foto de perfil",
        None,
        Gtk.FileChooserAction.OPEN,
        "Elegir",
        "Cancelar",
    )
    f = Gtk.FileFilter()
    f.set_name("Imágenes")
    for pat in ("*.png", "*.jpg", "*.jpeg", "*.webp", "*.PNG", "*.JPG", "*.JPEG", "*.WEBP"):
        f.add_pattern(pat)
    dlg.add_filter(f)
    res = dlg.run()
    if res == Gtk.ResponseType.ACCEPT:
        print(dlg.get_filename())
    dlg.destroy()
    sys.exit(0)
except Exception:
    sys.exit(1)
PY
    local rc=$?
    if [ "$rc" -ne 0 ]; then
        if command -v zenity >/dev/null 2>&1; then
            zenity --file-selection --title="Elige tu foto de perfil" --file-filter="Imágenes | *.png *.jpg *.jpeg *.webp" 2>/dev/null || true
        elif command -v kdialog >/dev/null 2>&1; then
            kdialog --getopenfilename "$HOME" "image/png image/jpeg image/webp" 2>/dev/null || true
        fi
    fi
}

poner_imagen() {
    local origen="${1:-}"
    [ -f "$origen" ] || { echo "No existe el archivo: $origen" >&2; exit 1; }
    local tmp
    tmp=$(mktemp "$HOME/.face.XXXXXX")
    if command -v magick >/dev/null 2>&1; then
        magick "${origen}[0]" -auto-orient -resize 512x512^ -gravity center -extent 512x512 "png:$tmp"
    elif python3 -c "import PIL" 2>/dev/null; then
        python3 - "$origen" "$tmp" <<'PY'
import sys
from PIL import Image, ImageOps
im = ImageOps.exif_transpose(Image.open(sys.argv[1])).convert("RGB")
lado = min(im.width, im.height)
izq = (im.width - lado) // 2
arr = (im.height - lado) // 2
im = im.crop((izq, arr, izq + lado, arr + lado)).resize((512, 512), Image.LANCZOS)
im.save(sys.argv[2], "PNG")
PY
    else
        rm -f "$tmp"
        echo "Necesitas ImageMagick (magick) o Pillow (python-pillow)." >&2
        exit 1
    fi
    if [ ! -s "$tmp" ]; then
        rm -f "$tmp"
        echo "No se pudo convertir la imagen." >&2
        exit 1
    fi
    chmod 644 "$tmp" && mv -f "$tmp" "$DESTINO"
    command -v notify-send >/dev/null 2>&1 && notify-send -a ORION -i "$DESTINO" "Foto de perfil actualizada" "Se verá en el bloqueo y al iniciar sesión." || true
    echo "Foto de perfil guardada en $DESTINO"
}

case "${1:-elegir}" in
    elegir)
        ruta=$(elegir_archivo)
        [ -n "${ruta:-}" ] || exit 0
        poner_imagen "$ruta"
        ;;
    poner)
        poner_imagen "${2:-}"
        ;;
    quitar)
        rm -f "$DESTINO"
        command -v notify-send >/dev/null 2>&1 && notify-send -a ORION "Foto de perfil eliminada" "Se volverá a mostrar tu inicial." || true
        echo "Foto de perfil eliminada"
        ;;
    *)
        echo "uso: avatar.sh elegir | poner <ruta> | quitar" >&2
        exit 2
        ;;
esac
