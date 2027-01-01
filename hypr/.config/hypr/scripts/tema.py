#!/usr/bin/env python3
"""Tema transaccional: preparar, validar y publicar una generación completa.

Matugen extrae acentos; los roles de superficie son neutros. La rotación reutiliza caché,
no recarga Hyprland y descarta peticiones que hayan quedado atrás.
"""
import colorsys
import fcntl
from contextlib import contextmanager
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

HOME = Path.home()
DIR = HOME / ".config/tema"
OUT = HOME / ".local/state/tema"
CACHE = OUT / "generaciones"
PATRON = re.compile(r"{{colors\.(\w+)\.default\.(hex|hex_stripped)}}")


def leer(nombre, defecto=""):
    try:
        return (OUT / nombre).read_text().strip()
    except OSError:
        return defecto


def atomico(ruta, texto):
    ruta.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=ruta.parent, delete=False) as f:
        f.write(texto)
    os.replace(f.name, ruta)


@contextmanager
def registro():
    # Registrar una petición y publicar su resultado usan el mismo cerrojo breve.
    with (OUT / "peticiones.lock").open("w") as archivo:
        fcntl.flock(archivo, fcntl.LOCK_EX)
        yield


def comando(args):
    return subprocess.run(args, capture_output=True, text=True, timeout=30, check=True).stdout.strip()


def luminancia(c):
    cs = [int(c.lstrip("#")[i:i+2], 16) / 255 for i in (0, 2, 4)]
    return sum(w * (v / 12.92 if v <= .04045 else ((v + .055) / 1.055) ** 2.4)
               for v, w in zip(cs, (.2126, .7152, .0722)))


def contraste(a, b):
    x, y = sorted((luminancia(a), luminancia(b)))
    return (y + .05) / (x + .05)


def mezcla(a, b, t):
    return "#" + "".join(f"{round(int(a[i:i+2],16)*(1-t)+int(b[i:i+2],16)*t):02x}" for i in (1,3,5))


def ajustar(c, fondo, minimo=4.5):
    destino = "#000000" if luminancia(fondo) > .5 else "#ffffff"
    for i in range(101):
        candidato = mezcla(c, destino, i/100)
        if contraste(candidato, fondo) >= minimo:
            return candidato
    return destino


def calibrar_saturacion(c, s_min, s_max):
    """Mantiene el carácter del wallpaper evitando acentos chillones o lavados."""
    r, g, b = (int(c.lstrip("#")[i:i+2], 16) / 255 for i in (0, 2, 4))
    h, l, s = colorsys.rgb_to_hls(r, g, b)
    if s >= 0.08:
        s = max(s_min, min(s_max, s))
    nr, ng, nb = colorsys.hls_to_rgb(h, l, s)
    return "#" + "".join(f"{max(0, min(255, round(v * 255))):02x}" for v in (nr, ng, nb))


def paleta(modo, variante, imagen, fijo=None):
    claro = variante == "claro"
    base = DIR / ("ayu-claro" if claro else "ayu") / "colores.css"
    p = dict(re.findall(r"@define-color\s+(\w+)\s+(#[\da-fA-F]{6})", base.read_text()))
    p.update(fondo="#f6f7f9" if claro else "#0f1114", texto="#1a1e24" if claro else "#eceff4",
             seleccion="#dfe4ec" if claro else "#1f242c", gris="#505866" if claro else "#a6afbe",
             borde="#cdd4df" if claro else "#2a303b")
    if modo == "wallpaper" and not fijo:
        datos = json.loads(comando(["matugen", "--dry-run", "--json", "hex", "--type", "scheme-tonal-spot",
                                    "--source-color-index", "0", "-m",
                                    "light" if claro else "dark", "image", str(imagen)]))["colors"]
        s_min, s_max = (0.30, 0.55) if claro else (0.32, 0.58)
        p["acento"] = calibrar_saturacion(datos["primary"]["default"]["color"], s_min, s_max)
        p["acento2"] = calibrar_saturacion(datos["tertiary"]["default"]["color"], s_min, s_max)
    if fijo:
        p.update(fijo)
    for nombre in ("acento", "acento2", "exito", "aviso", "peligro"):
        p[nombre] = ajustar(ajustar(p[nombre], p["fondo"]), p["seleccion"])
    p["sobreAcento"] = "#000000" if contraste(p["acento"], "#000000") >= contraste(p["acento"], "#ffffff") else "#ffffff"
    return p


def colores_ansi(p, claro):
    """16 colores ANSI calibrados (Grafito Editorial, sin neones y con buen contraste)."""
    if claro:
        c0 = p["texto"]
        c8 = ajustar("#596373", p["fondo"], 4.6)
        c1, c9 = p["peligro"], mezcla(p["peligro"], "#000000", 0.14)
        c2, c10 = p["exito"], mezcla(p["exito"], "#000000", 0.14)
        c3, c11 = p["aviso"], mezcla(p["aviso"], "#000000", 0.14)
        c4, c12 = p["acento"], mezcla(p["acento"], "#000000", 0.15)
        c5, c13 = p["acento2"], mezcla(p["acento2"], "#000000", 0.15)
        c6, c14 = "#256b68", "#32807c"
        c7, c15 = p["gris"], p["texto"]
    else:
        c0 = "#16191e"
        c8 = ajustar("#7a8596", p["fondo"], 4.6)
        c1, c9 = p["peligro"], mezcla(p["peligro"], "#ffffff", 0.16)
        c2, c10 = p["exito"], mezcla(p["exito"], "#ffffff", 0.16)
        c3, c11 = p["aviso"], mezcla(p["aviso"], "#ffffff", 0.16)
        c4, c12 = p["acento"], mezcla(p["acento"], "#ffffff", 0.18)
        c5, c13 = p["acento2"], mezcla(p["acento2"], "#ffffff", 0.18)
        c6, c14 = "#7cb5b0", "#98c9c4"
        c7, c15 = "#c8d0dc", p["texto"]
    return {f"c{i}": v for i, v in enumerate((c0, c1, c2, c3, c4, c5, c6, c7,
                                              c8, c9, c10, c11, c12, c13, c14, c15))}


def leer_jsonc(texto):
    """Parsea JSONC (comentarios // o /* */ y comas finales) sin romper strings."""
    limpio = []
    i, n = 0, len(texto)
    en_cadena = False
    while i < n:
        ch = texto[i]
        if en_cadena:
            limpio.append(ch)
            if ch == "\\" and i + 1 < n:
                limpio.append(texto[i + 1])
                i += 2
                continue
            if ch == '"':
                en_cadena = False
            i += 1
            continue
        if ch == '"':
            en_cadena = True
            limpio.append(ch)
            i += 1
        elif ch == "/" and i + 1 < n and texto[i + 1] == "/":
            i += 2
            while i < n and texto[i] != "\n":
                i += 1
        elif ch == "/" and i + 1 < n and texto[i + 1] == "*":
            i += 2
            while i + 1 < n and not (texto[i] == "*" and texto[i + 1] == "/"):
                i += 1
            i += 2
        else:
            limpio.append(ch)
            i += 1
    sin_comentarios = "".join(limpio)
    # Quitar comas finales fuera de strings antes de } o ]
    sin_comas = re.sub(r",(\s*[}\]])", r"\1", sin_comentarios)
    return json.loads(sin_comas)


def sincronizar_vscode(p, claro, ruta=None):
    """Actualiza solo las claves de tema/fuente en Code - OSS preservando la config personal."""
    destino = Path(ruta) if ruta else HOME / ".config/Code - OSS/User/settings.json"
    if not destino.exists():
        return False
    datos = leer_jsonc(destino.read_text())
    if not isinstance(datos, dict):
        return False
    superficie = "#eceff4" if claro else "#16191e"
    hondo = "#e5e9f0" if claro else "#0b0d10"
    borde = p.get("borde", "#cdd4df" if claro else "#2a303b")
    ansi = colores_ansi(p, claro)
    tema_base = "Default Light Modern" if claro else "Default Dark Modern"
    datos["workbench.colorTheme"] = tema_base
    datos["workbench.preferredDarkColorTheme"] = "Default Dark Modern"
    datos["workbench.preferredLightColorTheme"] = "Default Light Modern"
    datos["editor.fontFamily"] = "'GeistMono Nerd Font', monospace"
    datos["terminal.integrated.fontFamily"] = "'GeistMono Nerd Font'"
    datos["workbench.colorCustomizations"] = {
        "focusBorder": p["acento"] + "99",
        "foreground": p["texto"],
        "descriptionForeground": p["gris"],
        "widget.border": borde,
        "editor.background": p["fondo"],
        "editor.foreground": p["texto"],
        "editor.lineHighlightBackground": superficie,
        "editor.selectionBackground": p["seleccion"],
        "editor.inactiveSelectionBackground": p["seleccion"] + "aa",
        "editorCursor.foreground": p["acento"],
        "editorLineNumber.foreground": ansi["c8"],
        "editorLineNumber.activeForeground": p["acento"],
        "editorIndentGuide.background1": borde,
        "editorWidget.background": superficie,
        "editorWidget.border": borde,
        "editorGroup.border": borde,
        "editorGroupHeader.tabsBackground": hondo,
        "editorGroupHeader.tabsBorder": borde,
        "tab.activeBackground": p["fondo"],
        "tab.activeForeground": p["texto"],
        "tab.activeBorderTop": p["acento"],
        "tab.inactiveBackground": hondo,
        "tab.inactiveForeground": p["gris"],
        "tab.border": borde,
        "sideBar.background": superficie,
        "sideBar.foreground": p["texto"],
        "sideBar.border": borde,
        "sideBarSectionHeader.background": superficie,
        "sideBarSectionHeader.border": borde,
        "activityBar.background": hondo,
        "activityBar.foreground": p["texto"],
        "activityBar.inactiveForeground": p["gris"],
        "activityBar.activeBorder": p["acento"],
        "activityBar.border": borde,
        "activityBarBadge.background": p["acento"],
        "activityBarBadge.foreground": p["sobreAcento"],
        "badge.background": p["acento"],
        "badge.foreground": p["sobreAcento"],
        "textLink.foreground": p["acento"],
        "textLink.activeForeground": ansi["c12"],
        "scrollbarSlider.background": borde + "88",
        "scrollbarSlider.hoverBackground": p["gris"] + "66",
        "editorBracketHighlight.foreground1": p["acento"],
        "editorBracketHighlight.foreground2": p["acento2"],
        "editorBracketHighlight.foreground3": ansi["c6"],
        "statusBar.background": hondo,
        "statusBar.foreground": p["gris"],
        "statusBar.border": borde,
        "titleBar.activeBackground": hondo,
        "titleBar.activeForeground": p["texto"],
        "titleBar.inactiveBackground": hondo,
        "titleBar.inactiveForeground": p["gris"],
        "titleBar.border": borde,
        "panel.background": hondo,
        "panel.border": borde,
        "input.background": p["fondo"],
        "input.border": borde,
        "input.foreground": p["texto"],
        "list.activeSelectionBackground": p["seleccion"],
        "list.activeSelectionForeground": p["texto"],
        "list.hoverBackground": p["seleccion"] + "88",
        "list.inactiveSelectionBackground": p["seleccion"] + "aa",
        "button.background": p["acento"],
        "button.hoverBackground": ansi["c12"],
        "button.foreground": p["sobreAcento"],
        "terminal.background": p["fondo"],
        "terminal.foreground": p["texto"],
        "terminalCursor.foreground": p["acento"],
        "terminal.ansiBlack": ansi["c0"],
        "terminal.ansiRed": ansi["c1"],
        "terminal.ansiGreen": ansi["c2"],
        "terminal.ansiYellow": ansi["c3"],
        "terminal.ansiBlue": ansi["c4"],
        "terminal.ansiMagenta": ansi["c5"],
        "terminal.ansiCyan": ansi["c6"],
        "terminal.ansiWhite": ansi["c7"],
        "terminal.ansiBrightBlack": ansi["c8"],
        "terminal.ansiBrightRed": ansi["c9"],
        "terminal.ansiBrightGreen": ansi["c10"],
        "terminal.ansiBrightYellow": ansi["c11"],
        "terminal.ansiBrightBlue": ansi["c12"],
        "terminal.ansiBrightMagenta": ansi["c13"],
        "terminal.ansiBrightCyan": ansi["c14"],
        "terminal.ansiBrightWhite": ansi["c15"],
    }
    datos["editor.tokenColorCustomizations"] = {
        "comments": {"foreground": ansi["c8"], "fontStyle": "italic"},
        "strings": p["exito"],
        "numbers": p["aviso"],
        "keywords": p["acento2"],
        "functions": p["acento"],
        "types": ansi["c6"],
        "variables": p["texto"],
        "textMateRules": [
            {"scope": ["comment", "comment.line", "comment.block", "punctuation.definition.comment"], "settings": {"foreground": ansi["c8"], "fontStyle": "italic"}},
            {"scope": ["constant", "constant.numeric", "constant.language"], "settings": {"foreground": p["aviso"]}},
            {"scope": ["keyword", "storage.type", "storage.modifier"], "settings": {"foreground": p["acento2"]}},
            {"scope": ["entity.name.function", "support.function"], "settings": {"foreground": p["acento"]}},
            {"scope": ["entity.name.type", "support.type", "support.class"], "settings": {"foreground": ansi["c6"]}},
            {"scope": ["string", "string.quoted"], "settings": {"foreground": p["exito"]}},
            {"scope": ["punctuation", "meta.brace"], "settings": {"foreground": p["gris"]}},
        ],
    }
    nuevo = json.dumps(datos, indent=4, ensure_ascii=False) + "\n"
    if destino.read_text() != nuevo:
        atomico(destino, nuevo)
    return True


def renderizar(p, variante):
    claro = variante == "claro"
    superficie = "#eceff4" if claro else "#16191e"
    elevada = "#e4e8ef" if claro else "#1c2027"
    hondo = "#e5e9f0" if claro else "#0b0d10"
    borde = p.get("borde", "#cdd4df" if claro else "#2a303b")
    ansi = colores_ansi(p, claro)
    roles = {"surface": p["fondo"], "on_surface": p["texto"], "outline": p["gris"],
             "outline_variant": borde,
             "surface_container_lowest": hondo,
             "surface_container": superficie,
             "surface_container_highest": p["seleccion"], "primary": p["acento"],
             "tertiary": p["acento2"], "secondary": p["acento2"], "secondary_fixed_dim": p["acento2"],
             "tertiary_fixed_dim": p["acento2"], "error": p["peligro"], "on_primary": p["sobreAcento"]}
    archivos = {}
    for plantilla in (DIR / "plantillas").iterdir():
        if not plantilla.is_file():
            continue
        def reemplazar(m):
            color = roles[m[1]]
            return color[1:] if m[2] == "hex_stripped" else color
        contenido = PATRON.sub(reemplazar, plantilla.read_text())
        if "{{" in contenido:
            raise ValueError(f"Plantilla no resuelta: {plantilla.name}")
        archivos[plantilla.name] = contenido
    archivos["colores.css"] = "/* Generación ORION: superficies neutras, acento adaptable. */\n" + "".join(
        f"@define-color {n} {c};\n" for n, c in p.items())
    archivos["hyprland.lua"] = "return {\n" + "".join(f'    {n} = "{c[1:]}",\n' for n, c in p.items()) + "}\n"
    # Kitty: 16 colores ANSI editoriales calibrados + pestañas sobrias
    kitty_lineas = [
        "# Generado por tema.py (Grafito Editorial) · no editar a mano",
        f"background {p['fondo']}",
        f"foreground {p['texto']}",
        f"cursor {p['acento']}",
        f"cursor_text_color {p['sobreAcento']}",
        f"selection_background {p['seleccion']}",
        f"selection_foreground {p['texto']}",
        f"url_color {p['acento']}",
        f"tab_bar_background {p['fondo']}",
        f"active_tab_foreground {p['texto']}",
        f"active_tab_background {superficie}",
        "active_tab_font_style bold",
        f"inactive_tab_foreground {p['gris']}",
        f"inactive_tab_background {p['fondo']}",
        "inactive_tab_font_style normal",
    ] + [f"color{i} {ansi[f'c{i}']}" for i in range(16)]
    archivos["kitty.conf"] = "\n".join(kitty_lineas) + "\n"
    # btop: reemplazar tonos Ayu duros por la paleta editorial calibrada
    if "btop.theme" in archivos:
        bt = archivos["btop.theme"]
        for viejo, nuevo in (("#a9cf54", p["exito"]), ("#c4e677", ansi["c10"]),
                             ("#ecc54f", p["aviso"]), ("#ff555c", p["peligro"]),
                             ("#ff7a80", ansi["c9"]), ("#c79bff", p["acento2"])):
            bt = bt.replace(viejo, nuevo)
        archivos["btop.theme"] = bt
    # Neovim: tabla Lua para el esquema nativo grafito-editorial + lualine
    secundario = mezcla(p["fondo"], p["texto"], 0.80)
    archivos["nvim.lua"] = "\n".join([
        "-- Generado por tema.py (Grafito Editorial) · no editar a mano",
        "return {",
        f"    claro       = {'true' if claro else 'false'},",
        f'    fondo       = "{p["fondo"]}",',
        f'    superficie  = "{superficie}",',
        f'    elevada     = "{elevada}",',
        f'    seleccion   = "{p["seleccion"]}",',
        f'    borde       = "{borde}",',
        f'    texto       = "{p["texto"]}",',
        f'    secundario  = "{secundario}",',
        f'    comentario  = "{ansi["c8"]}",',
        f'    acento      = "{p["acento"]}",',
        f'    acento2     = "{p["acento2"]}",',
        f'    exito       = "{p["exito"]}",',
        f'    aviso       = "{p["aviso"]}",',
        f'    peligro     = "{p["peligro"]}",',
        f'    cian        = "{ansi["c6"]}",',
        f'    sobreAcento = "{p["sobreAcento"]}",',
        "}",
    ]) + "\n"
    # Vesktop (Discord): CSS unificado con bordes 1px e IBM Plex Sans + GeistMono
    clase_tema = ".theme-light, .visual-refresh.theme-light" if claro else ".theme-dark, .visual-refresh.theme-dark"
    rgb_txt = ", ".join(str(int(p["texto"][i:i+2], 16)) for i in (1, 3, 5))
    rgb_ac = ", ".join(str(int(p["acento"][i:i+2], 16)) for i in (1, 3, 5))
    archivos["vesktop.css"] = f"""/**
 * @name Grafito Editorial
 * @author orion
 * @description Tema dinámico generado por tema.py (superficies grafito, bordes 1px, IBM Plex Sans + GeistMono)
 * @version 3.0.0
 */

:root,
{clase_tema} {{
  --font-primary: "IBM Plex Sans", sans-serif !important;
  --font-display: "IBM Plex Sans", sans-serif !important;
  --font-code: "GeistMono Nerd Font", monospace !important;

  --ge-hondo:     {hondo};
  --ge-fondo:     {p["fondo"]};
  --ge-superficie:{superficie};
  --ge-seleccion: {p["seleccion"]};
  --ge-borde:     {borde};
  --ge-texto:     {p["texto"]};
  --ge-suave:     {secundario};
  --ge-gris:      {p["gris"]};
  --ge-acento:    {p["acento"]};
  --ge-acento2:   {p["acento2"]};
  --ge-exito:     {p["exito"]};
  --ge-aviso:     {p["aviso"]};
  --ge-peligro:   {p["peligro"]};
  --ge-sobre:     {p["sobreAcento"]};

  --background-primary:           var(--ge-fondo) !important;
  --background-secondary:         var(--ge-superficie) !important;
  --background-secondary-alt:     var(--ge-hondo) !important;
  --background-tertiary:          var(--ge-hondo) !important;
  --background-floating:          var(--ge-superficie) !important;
  --background-modifier-hover:    rgba({rgb_txt}, 0.06) !important;
  --background-modifier-active:   rgba({rgb_txt}, 0.10) !important;
  --background-modifier-selected: var(--ge-seleccion) !important;
  --channeltextarea-background:   var(--ge-superficie) !important;
  --input-background:             var(--ge-superficie) !important;
  --modal-background:             var(--ge-fondo) !important;
  --modal-footer-background:      var(--ge-superficie) !important;

  --background-base-lowest:    var(--ge-hondo) !important;
  --background-base-lower:     var(--ge-superficie) !important;
  --background-base-low:       var(--ge-fondo) !important;
  --background-surface-high:   var(--ge-superficie) !important;
  --background-surface-higher: var(--ge-seleccion) !important;
  --background-surface-highest:var(--ge-seleccion) !important;
  --bg-base-primary:           var(--ge-fondo) !important;
  --bg-base-secondary:         var(--ge-superficie) !important;
  --bg-base-tertiary:          var(--ge-hondo) !important;
  --bg-surface-raised:         var(--ge-superficie) !important;
  --bg-surface-overlay:        var(--ge-superficie) !important;
  --chat-background-default:   var(--ge-fondo) !important;

  --text-normal:        var(--ge-texto) !important;
  --text-default:       var(--ge-texto) !important;
  --text-strong:        var(--ge-texto) !important;
  --text-muted:         var(--ge-gris) !important;
  --text-subtle:        var(--ge-suave) !important;
  --header-primary:     var(--ge-texto) !important;
  --header-secondary:   var(--ge-suave) !important;
  --channels-default:   var(--ge-suave) !important;
  --interactive-normal: var(--ge-suave) !important;
  --interactive-hover:  var(--ge-texto) !important;
  --interactive-active: var(--ge-acento) !important;
  --interactive-muted:  var(--ge-gris) !important;
  --text-link:          var(--ge-acento) !important;

  --brand-500:                        var(--ge-acento) !important;
  --brand-560:                        var(--ge-acento) !important;
  --brand-experiment:                 var(--ge-acento) !important;
  --control-brand-foreground:         var(--ge-acento) !important;
  --button-filled-brand-background:   var(--ge-acento) !important;
  --button-filled-brand-text:         var(--ge-sobre) !important;
  --mention-foreground:               var(--ge-acento) !important;
  --mention-background:               rgba({rgb_ac}, 0.14) !important;
  --status-positive:                  var(--ge-exito) !important;
  --status-warning:                   var(--ge-aviso) !important;
  --status-danger:                    var(--ge-peligro) !important;

  --border-subtle: var(--ge-borde) !important;
  --border-faint:  rgba({rgb_txt}, 0.06) !important;
  --scrollbar-auto-thumb: rgba({rgb_txt}, 0.18) !important;
  --scrollbar-thin-thumb: rgba({rgb_txt}, 0.18) !important;
}}

code, pre, [class*="markup"] code {{
  font-family: "GeistMono Nerd Font", monospace !important;
}}

::selection {{ background: rgba({rgb_ac}, 0.26); }}
"""
    # Spicetify: esquema hex sin "#" (solo se aplica cuando Spotify/config-xpui.ini estén listos)
    archivos["spicetify.ini"] = "\n".join([
        "; Generado por tema.py (Grafito Editorial) · hex sin '#'",
        "[GrafitoEditorial]",
        f"text               = {p['texto'][1:]}",
        f"subtext            = {p['gris'][1:]}",
        f"main               = {p['fondo'][1:]}",
        f"main-elevated      = {superficie[1:]}",
        f"sidebar            = {hondo[1:]}",
        f"player             = {hondo[1:]}",
        f"card               = {superficie[1:]}",
        f"shadow             = {hondo[1:]}",
        f"selected-row       = {p['texto'][1:]}",
        f"button             = {p['acento'][1:]}",
        f"button-active      = {ansi['c12'][1:]}",
        f"button-disabled    = {ansi['c8'][1:]}",
        f"tab-active         = {p['seleccion'][1:]}",
        f"notification       = {p['acento2'][1:]}",
        f"notification-error = {p['peligro'][1:]}",
        f"misc               = {borde[1:]}",
        f"highlight          = {p['seleccion'][1:]}",
        f"highlight-elevated = {elevada[1:]}",
    ]) + "\n"
    # Colores de estados fijos, adaptados a su superficie y a su texto.
    for nombre in ("gtk3.css", "gtk4.css"):
        t = archivos[nombre]
        t = t.replace("#b8cc52", p["exito"]).replace("#e6c446", p["aviso"])
        t = t.replace("#a9cf54", p["exito"]).replace("#ecc54f", p["aviso"])
        for rol in ("accent", "destructive", "success", "warning", "error"):
            color = p[{"accent":"acento", "destructive":"peligro", "success":"exito", "warning":"aviso", "error":"peligro"}[rol]]
            encima = "#000000" if contraste(color,"#000000") >= contraste(color,"#ffffff") else "#ffffff"
            t = re.sub(rf"(@define-color {rol}_fg_color\s+)[^;]+", lambda m:m[1]+encima, t)
            t = re.sub(rf"(--{rol}-fg-color:\s*)[^;]+", lambda m:m[1]+encima, t)
        archivos[nombre] = t
    # Generar Firefox y el bloqueo antes de publicar, sin procesos durante la rotación.
    import importlib.util
    spec = importlib.util.spec_from_file_location("pintar_apps", Path(__file__).with_name("pintar-apps.py"))
    modulo = importlib.util.module_from_spec(spec); spec.loader.exec_module(modulo)
    archivos["firefox.css"] = modulo.firefox({n:c[1:] for n,c in p.items()})
    bloqueo = HOME / ".config/hypr/hyprlock.conf"
    if bloqueo.exists():
        t = bloqueo.read_text()
        for viejo, nombre in {"f19618":"acento","36a3d9":"acento2","e5e1cf":"texto","c2d94c":"exito","e6c446":"aviso","ff3333":"peligro","f07178":"peligro","5c6773":"gris","0b0e14":"fondo"}.items():
            t = t.replace(viejo,p[nombre][1:])
        archivos["hyprlock.conf"] = t
    return archivos


def publicar(carpeta):
    """Un único cambio de enlace publica todas las salidas. El marcador avisa a FileView."""
    enlace = OUT / "actual"
    if not enlace.exists():
        anterior = OUT / "generacion-inicial"
        anterior.mkdir(exist_ok=True)
        for p in OUT.iterdir():
            if p.is_file() and p.suffix in (".css", ".lua", ".ini", ".theme", ".conf"):
                shutil.copyfile(p, anterior / p.name)
        enlace.symlink_to(anterior, target_is_directory=True)
    for p in carpeta.iterdir():
        destino = OUT / p.name
        temporal = OUT / (p.name + ".enlace")
        temporal.unlink(missing_ok=True)
        temporal.symlink_to(Path("actual") / p.name)
        os.replace(temporal, destino)
    temporal = OUT / "actual.nuevo"
    temporal.unlink(missing_ok=True)
    temporal.symlink_to(carpeta, target_is_directory=True)
    os.replace(temporal, enlace)
    atomico(OUT / "version", str(time.time_ns()))


def generar(modo, variante, imagen, peticion):
    fijo = json.loads(leer("acento-fijo.json", "null"))
    fuente = Path(imagen) if imagen else OUT / "wallpaper"
    identidad = (str(fuente.resolve()), fuente.stat().st_mtime_ns, fuente.stat().st_size) if modo == "wallpaper" and not fijo else None
    plantillas = "".join(p.read_text() for p in sorted((DIR/"plantillas").iterdir()) if p.is_file())
    base = (DIR / ("ayu-claro" if variante == "claro" else "ayu") / "colores.css").read_text()
    clave = hashlib.sha256(repr((modo,variante,identidad,fijo,plantillas,base,Path(__file__).read_text())).encode()).hexdigest()
    carpeta = CACHE / clave
    if not (carpeta / "colores.css").exists():
        p = paleta(modo,variante,fuente,fijo)
        archivos = renderizar(p,variante)
        CACHE.mkdir(parents=True,exist_ok=True)
        with tempfile.TemporaryDirectory(dir=CACHE) as tmp:
            for nombre, texto in archivos.items():
                (Path(tmp)/nombre).write_text(texto)
            shutil.copytree(tmp,carpeta,dirs_exist_ok=True)
    with registro():
        if leer("peticion") != peticion:
            return False
        publicar(carpeta)
        atomico(OUT/"modo",modo); atomico(OUT/"variante",variante)
        preferencias()
    return True


def preferencias():
    atomico(OUT/"preferencias.json",json.dumps({"modo":leer("modo","ayu"),"variante":leer("variante","oscuro"),
        "fijado":(OUT/"acento-fijo.json").exists(), "reducirMovimiento":leer("movimiento_reducido","off")=="on"}))


def notificar(texto):
    subprocess.run(["notify-send","-a","Tema",texto],timeout=3,check=False)


def recargar(variante, anterior):
    # Sincroniza Code - OSS mediante merge JSONC seguro sin sobrescribir la config personal.
    try:
        css = leer("colores.css")
        p = dict(re.findall(r"@define-color\s+(\w+)\s+(#[\da-fA-F]{6})", css))
        if {"fondo", "texto", "acento", "acento2", "exito", "aviso", "peligro", "seleccion", "gris"} <= p.keys():
            sincronizar_vscode(p, variante == "claro")
    except (OSError, ValueError):
        pass
    # Las apps leen una generación coherente; no se reinician reglas ni temporizadores del compositor.
    for args in (["hyprctl","dispatch","colores_tema and colores_tema() or hl.dsp.no_op()"],
                 ["pkill","-SIGUSR1","-x","kitty"],
                 ["pkill","-SIGUSR1","-x","nvim"]):
        try: subprocess.run(args,timeout=5,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        except (OSError,subprocess.TimeoutExpired): pass
    # Guardia Spicetify: solo aplica si config-xpui.ini existe (Flatpak sin parchear no genera warnings)
    if shutil.which("spicetify") and (HOME / ".config/spicetify/config-xpui.ini").exists():
        try:
            subprocess.Popen(["spicetify", "apply", "-n"],
                             stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        except OSError:
            pass
    # Opera no lee el mod en marcha: --sincronizar solo deja el mod al día (se ve al próximo
    # arranque, como Firefox) y nunca reinicia Opera, para no cerrarlo en la rotación de wallpaper.
    # En segundo plano para no bloquear. Para verlo al momento: opera-gx.py --reiniciar.
    try:
        subprocess.Popen([str(HOME/".config/hypr/scripts/opera-gx.py"),"--sincronizar"],
                         stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    except OSError: pass
    if variante != anterior:
        for clave, valor in (("color-scheme","prefer-light" if variante=="claro" else "prefer-dark"),
                             ("gtk-theme","adw-gtk3" if variante=="claro" else "adw-gtk3-dark"),
                             ("icon-theme","Papirus-Light" if variante=="claro" else "Papirus-Dark")):
            subprocess.run(["gsettings","set","org.gnome.desktop.interface",clave,valor],timeout=5,check=False)


def main(args=None):
    args = sys.argv[1:] if args is None else args
    accion = args[0] if args else "estado"
    OUT.mkdir(parents=True,exist_ok=True)
    if accion in ("estado","modo"):
        print(leer("modo","ayu") + (" " + leer("variante","oscuro") + " " + ("auto" if leer("auto")=="on" else "manual") if accion=="estado" else "")); return 0
    if accion == "auto":
        if len(args)>1 and args[1] in ("on","off"):
            atomico(OUT/"auto",args[1]); (OUT/"ultimo_auto").unlink(missing_ok=True)
        else: print(leer("auto","off"))
        return 0
    if accion == "movimiento":
        atomico(OUT/"movimiento_reducido","on" if len(args)>1 and args[1]=="reducir" else "off"); preferencias(); return 0
    validas=("ayu","wallpaper","alternar","claro","oscuro","variante","automatico","aplicar","rotar","fijar","seguir")
    if accion not in validas:
        print("Acción de tema desconocida",file=sys.stderr); return 2
    peticion=str(time.time_ns())
    with registro():
        atomico(OUT/"peticion",peticion)
    with (OUT/"lock").open("w") as lock:
        fcntl.flock(lock,fcntl.LOCK_EX)
        if leer("peticion") != peticion: return 0
        modo=leer("modo","ayu"); variante=leer("variante","oscuro"); anterior=variante
        if accion=="rotar" and (modo!="wallpaper" or (OUT/"acento-fijo.json").exists()): return 0
        if accion=="automatico":
            atomico(OUT/"ultimo_auto",args[1])
            if leer("auto")!="on" or args[1]==variante: return 0
            variante=args[1]
        if accion in ("ayu","wallpaper"): modo=accion; (OUT/"acento-fijo.json").unlink(missing_ok=True)
        if accion=="alternar": modo="ayu" if modo=="wallpaper" else "wallpaper"; (OUT/"acento-fijo.json").unlink(missing_ok=True)
        if accion in ("claro","oscuro"): variante=accion
        if accion=="variante": variante="claro" if variante=="oscuro" else "oscuro"
        if accion=="fijar":
            p=dict(re.findall(r"@define-color\s+(\w+)\s+(#[\da-fA-F]{6})",leer("colores.css")))
            atomico(OUT/"acento-fijo.json",json.dumps({n:p[n] for n in ("acento","acento2")}))
        if accion=="seguir": (OUT/"acento-fijo.json").unlink(missing_ok=True); modo="wallpaper"
        try:
            if generar(modo,variante,args[1] if accion in ("aplicar","rotar") and len(args)>1 else None,peticion): recargar(variante,anterior)
        except (OSError,ValueError,KeyError,subprocess.SubprocessError) as e:
            print(f"No se pudo generar el tema: {type(e).__name__}",file=sys.stderr)
            if leer("error-tema")!="fallo":
                notificar("No se pudo actualizar el color. Se conserva la última paleta válida.")
            atomico(OUT/"error-tema","fallo"); return 1
        else: (OUT/"error-tema").unlink(missing_ok=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
