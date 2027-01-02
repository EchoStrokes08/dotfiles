"""Pruebas de Ollama bajo demanda (systemd-socket-proxyd) y guardias anti-despertar."""
import importlib.util
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPTS = RAIZ / "hypr/.config/hypr/scripts"
OLLAMA_SCRIPT = RAIZ / "instalar/ollama-bajo-demanda.sh"
OPT_SCRIPT = RAIZ / "instalar/optimizar-sistema.sh"

if str(SCRIPTS) not in sys.path:
    sys.path.insert(0, str(SCRIPTS))


def _cargar(nombre: str, ruta: Path):
    spec = importlib.util.spec_from_file_location(nombre, ruta)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


memoria = _cargar("memoria_od", SCRIPTS / "memoria.py")
sugerencias = _cargar("sugerencias_od", SCRIPTS / "sugerencias.py")


class OllamaBajoDemandaTest(unittest.TestCase):
    def test_sintaxis_bash(self):
        for script in (OLLAMA_SCRIPT, OPT_SCRIPT):
            r = subprocess.run(["bash", "-n", str(script)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, f"{script.name}: {r.stderr}")

    def test_simular_genera_unidades_y_limites(self):
        r = subprocess.run(["bash", str(OLLAMA_SCRIPT), "--simular"], capture_output=True, text=True, timeout=10)
        self.assertEqual(r.returncode, 0, r.stderr)
        out = r.stdout
        for esperado in (
            "ollama-proxy.socket",
            "ollama-proxy.service",
            'OLLAMA_HOST=127.0.0.1:11435',
            "StopWhenUnneeded=yes",
            "--exit-idle-time=5min",
            "MemoryHigh=4500M",
            "MemoryMax=6G",
            'OLLAMA_KEEP_ALIVE=3m',
            'OLLAMA_MAX_LOADED_MODELS=1',
            'OLLAMA_NUM_PARALLEL=1',
            "disable --now ollama.service",
            "enable --now ollama-proxy.socket",
        ):
            self.assertIn(esperado, out)

    def test_memoria_indexar_solo_si_activo_guardias(self):
        # Ollama dormido -> omite
        with patch.object(memoria, "_juego_activo", return_value=False), \
             patch.object(memoria, "_ram_disponible_mb", return_value=8000), \
             patch.object(memoria, "_ollama_servicio_activo", return_value=False):
            r = memoria.indexar(solo_si_activo=True)
            self.assertTrue(r.get("omitido"))
            self.assertIn("dormido", r["mensaje"])

        # Modo Juego activo -> omite
        with patch.object(memoria, "_juego_activo", return_value=True), \
             patch.object(memoria, "_ram_disponible_mb", return_value=8000), \
             patch.object(memoria, "_ollama_servicio_activo", return_value=True):
            r = memoria.indexar(solo_si_activo=True)
            self.assertTrue(r.get("omitido"))
            self.assertIn("Juego", r["mensaje"])

        # RAM libre baja (< 3500 MiB) -> omite
        with patch.object(memoria, "_juego_activo", return_value=False), \
             patch.object(memoria, "_ram_disponible_mb", return_value=2400), \
             patch.object(memoria, "_ollama_servicio_activo", return_value=True):
            r = memoria.indexar(solo_si_activo=True)
            self.assertTrue(r.get("omitido"))
            self.assertIn("RAM", r["mensaje"])

        # Todo libre y Ollama activo -> procede a indexar
        with tempfile.TemporaryDirectory() as tmp:
            fake_db = Path(tmp) / "memoria.db"
            with patch.object(memoria, "DB", fake_db), \
                 patch.object(memoria, "FUENTES", {}), \
                 patch.object(memoria, "ajustes", return_value={"pausada": False, "dominios": [], "carpetas": [], "olvidadas": []}), \
                 patch.object(memoria, "_juego_activo", return_value=False), \
                 patch.object(memoria, "_ram_disponible_mb", return_value=8000), \
                 patch.object(memoria, "_ollama_servicio_activo", return_value=True):
                r = memoria.indexar(solo_si_activo=True)
                self.assertNotIn("omitido", r)
                self.assertEqual(r["fuentes_actualizadas"], 0)

    def test_sugerencias_frase_no_despierta_ollama_dormido(self):
        with tempfile.TemporaryDirectory() as tmp:
            estado_dir = Path(tmp)
            fake_calc = {
                "saludo": "Buenos días",
                "datos": {"eventos": 0, "ayer": 0, "media": 0, "top_ayer": []},
                "recordatorios": [],
                "sugerencias": [],
            }
            with patch.object(sugerencias.b, "ESTADO", estado_dir), \
                 patch.object(sugerencias.b, "config", return_value={"sugerencias": {"ia": True}}), \
                 patch.object(sugerencias, "calcular", return_value=fake_calc), \
                 patch.object(sugerencias, "_ollama_dormido_bajo_demanda", return_value=True), \
                 patch.object(sugerencias.urllib.request, "urlopen", side_effect=AssertionError("No debe llamar a Ollama")):
                texto = sugerencias.frase()
            self.assertIn("Buenos días", texto)


if __name__ == "__main__":
    unittest.main()
