#!/usr/bin/env python3
"""Mantiene la configuración de descarga máxima en Steam y Heroic (Linux)."""
import argparse
import configparser
from datetime import datetime
import fcntl
import io
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

CABECERA_STEAM_DEV = "# Optimización de descargas Steam Linux (gestionado por ORION)"

STEAM_DEV_AJUSTES = {
    "@nClientDownloadEnableHTTP2PlatformLinux": "0",
    "@fDownloadRateImprovementToAddAnotherConnection": "1.0",
    "@cMaxInitialDownloadSources": "15",
    "@bDownloadThrottleDuringCloudSync": "0",
}

LEGENDARY_AJUSTES = {
    "max_workers": "16",
    "max_memory": "4096",
}

HEROIC_MAX_WORKERS = 0

PATRON_VDF = re.compile(r'\s+|//[^\n]*|"(?:\\.|[^"\\])*"|[{}]|.', re.DOTALL)
PATRON_LINEA_STEAM_DEV = re.compile(r"^(\s*)(@?[A-Za-z0-9_]+)(\s+)(\S+)(.*)$")


def analizar_vdf(texto: str):
    tokens = [
        t for t in PATRON_VDF.finditer(texto)
        if not t.group().isspace() and not t.group().startswith("//")
    ]
    indice = 0

    def objeto(anidado=False):
        nonlocal indice
        entradas = {}
        while indice < len(tokens):
            clave = tokens[indice]
            if clave.group() == "}" and anidado:
                indice += 1
                return entradas, clave.start()
            if not clave.group().startswith('"'):
                raise ValueError("Formato VDF no reconocido")
            nombre = json.loads(clave.group(), strict=False)
            indice += 1
            if indice >= len(tokens):
                raise ValueError("VDF incompleto")
            valor = tokens[indice]
            indice += 1
            if valor.group() == "{":
                hijos, cierre = objeto(True)
                entradas[nombre] = (hijos, valor.start(), cierre)
            elif valor.group().startswith('"'):
                entradas[nombre] = (json.loads(valor.group(), strict=False), valor.start(), valor.end())
            else:
                raise ValueError("Valor VDF no reconocido")
        if anidado:
            raise ValueError("Objeto VDF sin cierre")
        return entradas, len(texto)

    return objeto()[0]


def limpiar_limites_steam_vdf(texto: str) -> str:
    nodo = analizar_vdf(texto)
    for clave in ("InstallConfigStore", "Software", "Valve", "Steam"):
        entrada = nodo.get(clave)
        if not entrada or not isinstance(entrada[0], dict):
            return texto
        nodo = entrada[0]

    cambios = []
    for clave in ("DownloadThrottleKbps", "AutoUpdateWindowEnabled"):
        if clave in nodo:
            actual, inicio, fin = nodo[clave]
            if isinstance(actual, str) and actual != "0":
                cambios.append((inicio, fin, '"0"'))

    if not cambios:
        return texto

    nuevo = texto
    for inicio, fin, valor in sorted(cambios, reverse=True):
        nuevo = nuevo[:inicio] + valor + nuevo[fin:]

    analizar_vdf(nuevo)
    return nuevo


def actualizar_steam_dev(texto: str) -> str:
    if not texto.strip():
        lineas = [CABECERA_STEAM_DEV] + [f"{k} {v}" for k, v in STEAM_DEV_AJUSTES.items()]
        return "\n".join(lineas) + "\n"

    encontradas = set()
    lineas_out = []
    modificado = False

    for linea in texto.splitlines(keepends=True):
        sin_salto = linea.rstrip("\r\n")
        salto = linea[len(sin_salto):]
        coincidencia = PATRON_LINEA_STEAM_DEV.match(sin_salto)
        if coincidencia and not sin_salto.lstrip().startswith("#"):
            sangria, clave, sep, valor, resto = coincidencia.groups()
            if clave in STEAM_DEV_AJUSTES:
                encontradas.add(clave)
                objetivo = STEAM_DEV_AJUSTES[clave]
                if valor != objetivo:
                    sin_salto = f"{sangria}{clave}{sep}{objetivo}{resto}"
                    modificado = True
                lineas_out.append(sin_salto + salto)
                continue
        lineas_out.append(linea)

    faltantes = [k for k in STEAM_DEV_AJUSTES if k not in encontradas]
    if faltantes:
        modificado = True
        if lineas_out and not lineas_out[-1].endswith("\n"):
            lineas_out[-1] += "\n"
        for clave in faltantes:
            lineas_out.append(f"{clave} {STEAM_DEV_AJUSTES[clave]}\n")

    if not modificado:
        return texto

    resultado = "".join(lineas_out)
    if not resultado.endswith("\n"):
        resultado += "\n"
    return resultado


def actualizar_heroic_json(texto: str) -> str:
    datos = json.loads(texto)
    if not isinstance(datos, dict):
        raise ValueError("El config.json de Heroic debe ser un objeto JSON")

    ajustes = datos.get("defaultSettings")
    if ajustes is None:
        ajustes = {}
        datos["defaultSettings"] = ajustes
    elif not isinstance(ajustes, dict):
        raise ValueError("defaultSettings en config.json de Heroic no es un objeto")

    actual = ajustes.get("maxWorkers")
    if type(actual) is int and actual == HEROIC_MAX_WORKERS:
        return texto

    ajustes["maxWorkers"] = HEROIC_MAX_WORKERS
    return json.dumps(datos, indent=2, ensure_ascii=False) + "\n"


def actualizar_legendary_ini(texto: str) -> str:
    cfg = configparser.ConfigParser(interpolation=None)
    cfg.optionxform = str
    if texto.strip():
        cfg.read_string(texto)

    seccion = next((s for s in cfg.sections() if s.lower() == "legendary"), None)
    if seccion is not None:
        ya_ok = all(
            cfg.has_option(seccion, k) and cfg.get(seccion, k).strip() == v
            for k, v in LEGENDARY_AJUSTES.items()
        )
        if ya_ok:
            return texto
    else:
        seccion = "Legendary"
        cfg.add_section(seccion)

    for clave, valor in LEGENDARY_AJUSTES.items():
        cfg.set(seccion, clave, valor)

    buffer = io.StringIO()
    cfg.write(buffer)
    resultado = buffer.getvalue()
    if not resultado.endswith("\n"):
        resultado += "\n"
    return resultado


def escribir_atomico(ruta: Path, contenido: str, respaldo_prefijo: str | None = None) -> bool:
    existe = ruta.is_file()
    if existe and ruta.read_text(encoding="utf-8", errors="replace") == contenido:
        return False

    ruta.parent.mkdir(parents=True, exist_ok=True)
    if existe and respaldo_prefijo:
        marca = datetime.now().strftime("%Y%m%d-%H%M%S-%f")
        copia = ruta.with_name(f"{ruta.name}.{respaldo_prefijo}-{marca}")
        shutil.copy2(ruta, copia)

    fd, temporal = tempfile.mkstemp(prefix=".orion-descargas-", dir=ruta.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as salida:
            salida.write(contenido)
        if existe:
            shutil.copymode(ruta, temporal)
        else:
            os.chmod(temporal, 0o644)
        os.replace(temporal, ruta)
    finally:
        Path(temporal).unlink(missing_ok=True)
    return True


def proceso_abierto(nombre: str) -> bool:
    resultado = subprocess.run(
        ["pgrep", "-u", str(os.getuid()), "-x", nombre],
        stdout=subprocess.DEVNULL,
    ).returncode
    if resultado not in (0, 1):
        raise ValueError(f"No se pudo comprobar si {nombre} está abierto")
    return resultado == 0


def _deduplicar_directorios(candidatos: list[Path]) -> list[Path]:
    vistas = set()
    resultado = []
    for ruta in candidatos:
        if not ruta.is_dir():
            continue
        real = ruta.resolve()
        if real in vistas:
            continue
        vistas.add(real)
        resultado.append(ruta)
    return resultado


def raices_steam(home: Path) -> list[Path]:
    return _deduplicar_directorios([
        home / ".local/share/Steam",
        home / ".steam/steam",
        home / ".var/app/com.valvesoftware.Steam/.local/share/Steam",
    ])


def raices_heroic(home: Path) -> list[Path]:
    return _deduplicar_directorios([
        home / ".config/heroic",
        home / ".var/app/com.heroicgameslauncher.hgl/config/heroic",
    ])


def rutas_legendary(home: Path) -> list[Path]:
    rutas = []
    for raiz in raices_heroic(home):
        rutas.append(raiz / "legendaryConfig/legendary/config.ini")
    standalone = home / ".config/legendary"
    if standalone.is_dir():
        rutas.append(standalone / "config.ini")
    return rutas


def _procesar_archivo(
    ruta: Path,
    transformar,
    args,
    respaldo_prefijo: str | None = None,
    etiqueta: str = "",
) -> bool:
    original = ruta.read_text(encoding="utf-8", errors="replace") if ruta.is_file() else ""
    nuevo = transformar(original)
    if ruta.is_file() and nuevo == original:
        return False

    if args.simular:
        if not args.automatico:
            print(f"[simular] Actualizar {etiqueta or ruta}")
        return True

    cambio = escribir_atomico(ruta, nuevo, respaldo_prefijo=respaldo_prefijo)
    if cambio and not args.automatico:
        print(f"Actualizado: {etiqueta or ruta}")
    return cambio


def aplicar(args) -> list[str]:
    home = Path.home()
    acciones = []
    steam_activo = proceso_abierto("steam")
    heroic_activo = proceso_abierto("heroic")
    legendary_activo = proceso_abierto("legendary")

    for raiz in raices_steam(home):
        steam_dev = raiz / "steam_dev.cfg"
        if _procesar_archivo(steam_dev, actualizar_steam_dev, args, etiqueta=str(steam_dev)):
            acciones.append(str(steam_dev))

        config_vdf = raiz / "config/config.vdf"
        if config_vdf.is_file():
            if steam_activo:
                if not args.automatico:
                    print(f"Omitido (Steam abierto): {config_vdf}")
            elif _procesar_archivo(
                config_vdf,
                limpiar_limites_steam_vdf,
                args,
                respaldo_prefijo="antes-descargas",
                etiqueta=str(config_vdf),
            ):
                acciones.append(str(config_vdf))

    for raiz in raices_heroic(home):
        config_json = raiz / "config.json"
        if config_json.is_file():
            if heroic_activo:
                if not args.automatico:
                    print(f"Omitido (Heroic abierto): {config_json}")
            elif _procesar_archivo(
                config_json,
                actualizar_heroic_json,
                args,
                respaldo_prefijo="antes-descargas",
                etiqueta=str(config_json),
            ):
                acciones.append(str(config_json))

    for config_ini in rutas_legendary(home):
        if legendary_activo:
            if not args.automatico:
                print(f"Omitido (Legendary abierto): {config_ini}")
            continue
        if _procesar_archivo(
            config_ini,
            actualizar_legendary_ini,
            args,
            respaldo_prefijo="antes-descargas",
            etiqueta=str(config_ini),
        ):
            acciones.append(str(config_ini))

    if not acciones and not args.automatico:
        print("Sin cambios: Steam y Heroic ya están configurados para descarga máxima.")
    return acciones


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--simular", action="store_true", help="muestra cambios sin escribir archivos")
    parser.add_argument("--automatico", action="store_true", help="modo silencioso para systemd")
    args = parser.parse_args()

    bloqueo = Path(os.environ.get("XDG_STATE_HOME", str(Path.home() / ".local/state"))) / "orion-descargas"
    bloqueo.mkdir(parents=True, exist_ok=True, mode=0o700)
    with (bloqueo / "lock").open("w", encoding="utf-8") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        aplicar(args)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, configparser.Error) as error:
        raise SystemExit(str(error))
