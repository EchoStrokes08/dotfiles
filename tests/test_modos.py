"""Pruebas del Orquestador de Modos de Entorno (modos_entorno.py) en directorio temporal con mocks."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPT = RAIZ / "hypr/.config/hypr/scripts/modos_entorno.py"

spec = importlib.util.spec_from_file_location("modos_entorno", SCRIPT)
me = importlib.util.module_from_spec(spec)
spec.loader.exec_module(me)


class ModosEntornoTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = Path(self.tmp.name)
        self.patches = [
            patch.object(me, "MODO_FILE", self.base / "orion-modo.json"),
            patch.object(me, "PREVIO_FILE", self.base / "orion-modo-previo.json"),
            patch.object(me, "INHIBIDOR_PID", self.base / "inhibidor.pid"),
            patch.object(me, "_run", return_value=(0, "", "")),
            patch.object(me.shutil, "which", return_value="/usr/bin/mock"),
            patch.object(me, "capturar_instantanea", return_value={
                "perfil": "balanced", "brillo": 75, "micro_mute": False,
                "dnd": False, "blur": True, "animaciones": True, "dim_inactive": False,
            }),
        ]
        for p in self.patches:
            p.start()

    def tearDown(self):
        for p in reversed(self.patches):
            p.stop()
        self.tmp.cleanup()

    def test_modo_invalido(self):
        self.assertFalse(me.activar_modo("inexistente")["ok"])

    def test_transicion_bateria_enfoque_y_restauracion_normal(self):
        with patch.object(me, "_leer_brillo", return_value=75), \
             patch.object(me, "_top_consumidores", return_value=[{"pid": 1, "comm": "a", "cpu_pct": 10.0, "ram_pct": 1.0, "rss_mb": 50.0}] * 3), \
             patch.object(me, "_run", return_value=(0, "", "")) as mock_run:
            res_bat = me.activar_modo("bateria")
        self.assertTrue(res_bat["ok"])
        self.assertEqual(res_bat["modo"], "bateria")
        self.assertIn("Brillo ajustado a 45%", res_bat["acciones"])
        mock_run.assert_any_call(["brightnessctl", "set", "45%"], timeout=3.0)
        self.assertEqual(len(res_bat["top_consumidores"]), 3)
        self.assertTrue((self.base / "orion-modo-previo.json").exists())

        # Si el brillo ya está por debajo de 45%, no lo reduce
        with patch.object(me, "_leer_brillo", return_value=40), \
             patch.object(me, "_top_consumidores", return_value=[]), \
             patch.object(me, "_run", return_value=(0, "", "")) as mock_run_low:
            res_bat_low = me.activar_modo("bateria")
        self.assertTrue(res_bat_low["ok"])
        self.assertFalse(any("Brillo ajustado" in a for a in res_bat_low["acciones"]))
        self.assertFalse(any(c.args[0][0] == "brightnessctl" for c in mock_run_low.call_args_list))

        # Cambiar a enfoque conserva la instantánea original
        res_enf = me.activar_modo("enfoque")
        self.assertTrue(res_enf["ok"])
        self.assertEqual(json.loads((self.base / "orion-modo-previo.json").read_text())["perfil"], "balanced")

        # Volver a normal restaura y borra la instantánea
        res_norm = me.activar_modo("normal")
        self.assertTrue(res_norm["ok"])
        self.assertEqual(res_norm["modo"], "normal")
        self.assertFalse((self.base / "orion-modo-previo.json").exists())
        self.assertTrue(any("Blur restaurado" in a for a in res_norm["acciones"]))

    def test_dry_run_no_escribe_estado(self):
        res = me.activar_modo("presentacion", dry_run=True)
        self.assertTrue(res["ok"])
        self.assertTrue(res["dry_run"])
        self.assertFalse((self.base / "orion-modo.json").exists())
        self.assertFalse((self.base / "orion-modo-previo.json").exists())

    def test_inhibidor_presentacion_se_limpia_al_salir(self):
        fake_pid = self.base / "inhibidor.pid"
        fake_pid.write_text("999999")
        with patch.object(me.os, "kill") as mock_kill:
            res = me.activar_modo("normal")
        self.assertTrue(res["ok"])
        mock_kill.assert_called_once()
        self.assertFalse(fake_pid.exists())


if __name__ == "__main__":
    unittest.main()
