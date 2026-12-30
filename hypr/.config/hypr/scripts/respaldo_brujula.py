#!/usr/bin/env python3
"""Estado y ejecución del respaldo automático hacia GitHub (git commit + push)."""
import os
from pathlib import Path
import subprocess
import sys


REPO = Path.home() / "dotfiles"
RESPALDO = REPO / "respaldo/respaldo.sh"
ESTADO = Path(os.environ.get("XDG_STATE_HOME", Path.home() / ".local/state")) / "respaldo"


def comando_terminal():
    return ["kitty", "--class", "kitty-salud", "--hold", "-e", sys.executable, str(Path(__file__).resolve())]


def cambios_pendientes(repo=None):
    ruta = Path(repo) if repo is not None else REPO
    try:
        salida = subprocess.check_output(
            ["git", "-C", str(ruta), "status", "--porcelain"],
            text=True, timeout=5, stderr=subprocess.DEVNULL,
        )
    except (OSError, subprocess.SubprocessError):
        return 0
    return sum(1 for linea in salida.splitlines() if linea.strip())


def commits_sin_subir(repo=None):
    ruta = Path(repo) if repo is not None else REPO
    try:
        up = subprocess.check_output(
            ["git", "-C", str(ruta), "rev-parse", "--abbrev-ref", "--symbolic-full-name", "@{u}"],
            text=True, timeout=5, stderr=subprocess.DEVNULL,
        ).strip()
        if not up:
            return 0
        salida = subprocess.check_output(
            ["git", "-C", str(ruta), "rev-list", "--count", f"{up}..HEAD"],
            text=True, timeout=5, stderr=subprocess.DEVNULL,
        ).strip()
        return int(salida or 0)
    except (OSError, ValueError, subprocess.SubprocessError):
        return 0


def ultima_copia(estado=None, repo=None):
    dir_estado = Path(estado) if estado is not None else ESTADO
    marca = dir_estado / "ultima"
    try:
        valor = int(marca.read_text().strip() or 0)
        if valor > 0:
            return valor
    except (OSError, ValueError):
        pass

    ruta = Path(repo) if repo is not None else REPO
    try:
        salida = subprocess.check_output(
            ["git", "-C", str(ruta), "log", "-1", "--format=%ct", "@{u}"],
            text=True, timeout=5, stderr=subprocess.DEVNULL,
        ).strip()
        return int(salida or 0)
    except (OSError, ValueError, subprocess.SubprocessError):
        return 0


def copiar():
    if not RESPALDO.is_file():
        print("Falta el script de respaldo en ~/dotfiles/respaldo/respaldo.sh.")
        return 1
    return subprocess.run([str(RESPALDO), "ahora"]).returncode


if __name__ == "__main__":
    try:
        sys.exit(copiar())
    except (OSError, ValueError, subprocess.SubprocessError) as error:
        sys.exit(f"No se pudo iniciar la copia de seguridad en GitHub: {error}")
