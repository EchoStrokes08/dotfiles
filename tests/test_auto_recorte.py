"""Tests unitarios para auto_recorte.py (detección de bordes vacíos para VentanaViva)."""
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from PIL import Image, ImageDraw

RAIZ = Path(__file__).resolve().parent.parent
SCRIPT = RAIZ / "hypr/.config/hypr/scripts/auto_recorte.py"

sys.path.insert(0, str(SCRIPT.parent))
import auto_recorte  # noqa: E402


class DetectarRecorteTests(unittest.TestCase):
    def test_bordes_negros_letterbox_y_pillarbox(self):
        img = Image.new("RGB", (400, 200), (0, 0, 0))
        draw = ImageDraw.Draw(img)
        draw.rectangle([80, 24, 319, 175], fill=(220, 140, 60))

        res = auto_recorte.detectar_recorte(img)
        self.assertTrue(res["ok"], res)
        self.assertAlmostEqual(res["x"], 0.20, delta=0.02)
        self.assertAlmostEqual(res["y"], 0.12, delta=0.02)
        self.assertAlmostEqual(res["w"], 0.60, delta=0.02)
        self.assertAlmostEqual(res["h"], 0.76, delta=0.02)

    def test_bordes_gris_discord(self):
        bg = (0x1E, 0x1F, 0x22)
        img = Image.new("RGB", (320, 180), bg)
        draw = ImageDraw.Draw(img)
        draw.rectangle([64, 18, 255, 143], fill=(90, 180, 230))

        res = auto_recorte.detectar_recorte(img)
        self.assertTrue(res["ok"], res)
        self.assertAlmostEqual(res["x"], 64 / 320, delta=0.02)
        self.assertAlmostEqual(res["y"], 18 / 180, delta=0.02)
        self.assertAlmostEqual(res["w"], 192 / 320, delta=0.02)
        self.assertAlmostEqual(res["h"], 126 / 180, delta=0.02)

    def test_imagen_toda_negra(self):
        img = Image.new("RGB", (200, 120), (0, 0, 0))
        res = auto_recorte.detectar_recorte(img)
        self.assertEqual(res, {"ok": False, "motivo": "sin_contenido"})

    def test_imagen_llena_sin_bordes(self):
        img = Image.new("RGB", (200, 120))
        px = img.load()
        for y in range(120):
            for x in range(200):
                px[x, y] = ((x * 255) // 199, (y * 255) // 119, ((x + y) * 127) // 318)
        res = auto_recorte.detectar_recorte(img)
        self.assertEqual(res, {"ok": False, "motivo": "ya_ajustado"})

    def test_borde_externo_fino_no_bloquea_recorte(self):
        img = Image.new("RGB", (400, 200), (0, 0, 0))
        draw = ImageDraw.Draw(img)
        draw.rectangle([0, 0, 399, 199], outline=(160, 165, 175), width=2)
        draw.rectangle([80, 24, 319, 175], fill=(220, 140, 60))

        res = auto_recorte.detectar_recorte(img)
        self.assertTrue(res["ok"], res)
        self.assertAlmostEqual(res["x"], 0.20, delta=0.03)
        self.assertAlmostEqual(res["y"], 0.12, delta=0.03)
        self.assertAlmostEqual(res["w"], 0.60, delta=0.03)
        self.assertAlmostEqual(res["h"], 0.76, delta=0.03)

    def test_cli_borrar_elimina_archivo(self):
        img = Image.new("RGB", (200, 120), (0, 0, 0))
        draw = ImageDraw.Draw(img)
        draw.rectangle([40, 20, 159, 99], fill=(200, 200, 80))

        with tempfile.NamedTemporaryFile(suffix=".png", delete=False) as tf:
            ruta = Path(tf.name)
        img.save(ruta)
        self.assertTrue(ruta.exists())

        proc = subprocess.run(
            [sys.executable, str(SCRIPT), "--borrar", str(ruta)],
            capture_output=True,
            text=True,
            check=True,
        )
        res = json.loads(proc.stdout.strip())
        self.assertTrue(res["ok"], res)
        self.assertFalse(ruta.exists())

    def test_cli_archivo_inexistente_devuelve_error(self):
        proc = subprocess.run(
            [sys.executable, str(SCRIPT), "/tmp/no-existe-auto-recorte-12345.png"],
            capture_output=True,
            text=True,
            check=True,
        )
        res = json.loads(proc.stdout.strip())
        self.assertEqual(res, {"ok": False, "motivo": "error"})


if __name__ == "__main__":
    unittest.main()
