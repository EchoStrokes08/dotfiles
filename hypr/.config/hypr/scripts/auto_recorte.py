#!/usr/bin/env python3
"""Detecta el rectángulo real de contenido dentro de una captura con bordes vacíos/negros.

Uso: auto_recorte.py [--borrar] <ruta_imagen>
Imprime JSON: {"ok": true, "x": ..., "y": ..., "w": ..., "h": ...} (coordenadas 0..1)
o {"ok": false, "motivo": "sin_contenido" | "ya_ajustado" | "error"}.
"""
import argparse
import json
import os
import statistics
import sys

from PIL import Image

TOL = 20
UMBRAL_BORDE = 0.85
UMBRAL_VACIA = 0.975
MIN_FRAC = 0.15
MAX_FRAC = 0.96


def color_borde(muestra):
    """Devuelve (mr, mg, mb, ratio_uniforme) a partir de una lista de píxeles RGB."""
    if not muestra:
        return (0, 0, 0, 0.0)
    rs = [p[0] for p in muestra]
    gs = [p[1] for p in muestra]
    bs = [p[2] for p in muestra]
    mr = statistics.median(rs)
    mg = statistics.median(gs)
    mb = statistics.median(bs)
    uniformes = sum(
        1 for r, g, b in muestra
        if max(abs(r - mr), abs(g - mg), abs(b - mb)) <= TOL
    )
    return (mr, mg, mb, uniformes / len(muestra))


def es_linea_vacia(pixeles_linea, bg, tol=TOL, umbral=UMBRAL_VACIA):
    if not pixeles_linea:
        return False
    mr, mg, mb = bg
    vacios = sum(
        1 for r, g, b in pixeles_linea
        if max(abs(r - mr), abs(g - mg), abs(b - mb)) <= tol
    )
    return (vacios / len(pixeles_linea)) >= umbral


def buscar_inicio_margen(obtener_linea, limite: int, inset: int, profundidad: int) -> int:
    """Devuelve cuántos píxeles recortar desde un borde, saltando filos/esquinas finas."""
    max_d = min(profundidad, limite - 3)
    for d in range(inset, max_d + 1):
        mr, mg, mb, ratio = color_borde(obtener_linea(d))
        if ratio < UMBRAL_BORDE:
            continue
        bg = (mr, mg, mb)
        if not es_linea_vacia(obtener_linea(d + 1), bg) or not es_linea_vacia(obtener_linea(d + 2), bg):
            continue
        pos = d + 3
        while pos < limite and es_linea_vacia(obtener_linea(pos), bg):
            pos += 1
        return pos if pos > d + 2 else 0
    return 0


def detectar_recorte(img: Image.Image) -> dict:
    rgb = img.convert("RGB")
    if rgb.width < 16 or rgb.height < 16:
        return {"ok": False, "motivo": "sin_contenido"}

    if rgb.width > 320:
        nuevo_alto = max(16, round(rgb.height * (320 / rgb.width)))
        rgb = rgb.resize((320, nuevo_alto), Image.Resampling.BILINEAR)

    w, h = rgb.size
    px = rgb.load()
    inset = max(1, min(3, min(w, h) // 40))
    profundidad = max(inset, min(10, min(w, h) // 18))

    # Top y Bottom
    x0_h, x1_h = inset, w - inset
    top = buscar_inicio_margen(
        lambda y: [px[x, y] for x in range(x0_h, x1_h)],
        h - inset,
        inset,
        profundidad,
    )
    bot_trim = buscar_inicio_margen(
        lambda d: [px[x, h - 1 - d] for x in range(x0_h, x1_h)],
        h - top,
        inset,
        profundidad,
    )
    bottom = h - bot_trim

    # Rango vertical para muestrear izquierda/derecha sin que las esquinas redondeadas ensucien el borde
    y0_s = max(top, profundidad)
    y1_s = min(bottom, h - profundidad)
    if (y1_s - y0_s) >= 8:
        y0, y1 = y0_s, y1_s
    elif (bottom - top) >= 8:
        y0, y1 = top, bottom
    else:
        y0, y1 = inset, h - inset

    # Left y Right
    left = buscar_inicio_margen(
        lambda x: [px[x, y] for y in range(y0, y1)],
        w - inset,
        inset,
        profundidad,
    )
    right_trim = buscar_inicio_margen(
        lambda d: [px[w - 1 - d, y] for y in range(y0, y1)],
        w - left,
        inset,
        profundidad,
    )
    right = w - right_trim

    if right <= left or bottom <= top:
        return {"ok": False, "motivo": "sin_contenido"}

    nx = left / w
    ny = top / h
    nw = (right - left) / w
    nh = (bottom - top) / h

    if nw < MIN_FRAC or nh < MIN_FRAC:
        return {"ok": False, "motivo": "sin_contenido"}
    if nw > MAX_FRAC and nh > MAX_FRAC:
        return {"ok": False, "motivo": "ya_ajustado"}

    nw = max(MIN_FRAC, min(1.0, nw))
    nh = max(MIN_FRAC, min(1.0, nh))
    nx = max(0.0, min(1.0 - nw, nx))
    ny = max(0.0, min(1.0 - nh, ny))

    return {
        "ok": True,
        "x": round(nx, 4),
        "y": round(ny, 4),
        "w": round(nw, 4),
        "h": round(nh, 4),
    }


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Detecta bordes vacíos en una imagen.")
    parser.add_argument("ruta", help="Ruta a la imagen a analizar")
    parser.add_argument("--borrar", action="store_true", help="Borra el archivo tras analizarlo")
    args = parser.parse_args(argv)

    try:
        with Image.open(args.ruta) as img:
            res = detectar_recorte(img)
    except Exception:
        res = {"ok": False, "motivo": "error"}
    finally:
        if args.borrar:
            try:
                os.remove(args.ruta)
            except OSError:
                pass

    print(json.dumps(res))
    return 0


if __name__ == "__main__":
    sys.exit(main())
