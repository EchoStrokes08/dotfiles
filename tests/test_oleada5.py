"""Pruebas de la Oleada 5: memoria Opera GX, búsqueda cmd/cod, guardia anti-secretos e imagen multimodal."""
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPTS = RAIZ / "hypr/.config/hypr/scripts"
sys.path.insert(0, str(SCRIPTS))

import agente  # noqa: E402
import buscar  # noqa: E402
import memoria  # noqa: E402


class Oleada5(unittest.TestCase):
    def test_memoria_fuente_web_opera_gx(self):
        with tempfile.TemporaryDirectory() as t:
            home = Path(t)
            db = home / ".config/opera-gx/History"
            db.parent.mkdir(parents=True)
            epoch_webkit = 11644473600
            ahora_webkit = int((time.time() + epoch_webkit) * 1_000_000)
            con = sqlite3.connect(db)
            con.execute(
                "CREATE TABLE urls (url TEXT, title TEXT, hidden INTEGER, typed_count INTEGER, visit_count INTEGER, last_visit_time INTEGER)"
            )
            con.execute(
                "INSERT INTO urls VALUES (?, ?, 0, 2, 5, ?)",
                ("https://archlinux.org/wiki/#top", "ArchWiki - Inicio", ahora_webkit),
            )
            con.execute(
                "INSERT INTO urls VALUES (?, ?, 0, 1, 1, ?)",
                ("https://accounts.google.com/signin", "Iniciar sesión", ahora_webkit),
            )
            con.commit()
            con.close()

            with patch.object(memoria, "HOME", home):
                items = list(memoria.fuente_web())

            self.assertEqual(len(items), 1)
            clave, titulo, leer = items[0]
            self.assertEqual(clave, "web:https://archlinux.org/wiki/")
            self.assertEqual(titulo, "ArchWiki - Inicio")
            filas = leer()
            self.assertIn("Opera GX", filas[0][4])

    def test_buscar_comandos_y_codigo(self):
        salida_atuin = "0\t/home/orion/dotfiles\tgit status\n1\t/tmp\tbadcmd\n0\t/home/orion/dotfiles\tgit status\n"
        with patch.object(buscar.shutil, "which", return_value="/usr/bin/atuin"), \
                patch.object(buscar.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, stdout=salida_atuin)):
            res = buscar.comandos("git")
        self.assertEqual(len(res), 2)
        self.assertEqual(res[0]["cmd"], ["wl-copy", "git status"])
        self.assertIn("✓", res[0]["detalle"])
        self.assertIn("✗", res[1]["detalle"])

        with tempfile.TemporaryDirectory() as t:
            home = Path(t)
            proy = home / "proyectos"
            proy.mkdir()
            (proy / "demo.py").write_text("hola = 'oleada5_unica'\n")
            with patch.object(buscar, "HOME", home):
                res_cod = buscar.codigo("oleada5_unica")
            self.assertEqual(len(res_cod), 1)
            self.assertEqual(res_cod[0]["nombre"], "demo.py:1")
            self.assertEqual(res_cod[0]["cmd"][:3], ["kitty", "-e", "nvim"])

    def test_agente_imagen_multimodal_y_limpieza_en_guardar(self):
        msgs = [{"role": "user", "content": "Qué ves", "imagen": {"mime": "image/png", "b64": "AAAA"}}]
        oa_google = agente.a_openai(msgs, google=True)
        self.assertIsInstance(oa_google[0]["content"], list)
        self.assertEqual(oa_google[0]["content"][1]["type"], "image_url")
        self.assertTrue(oa_google[0]["content"][1]["image_url"]["url"].startswith("data:image/png;base64,"))

        oa_otro = agente.a_openai(msgs, google=False)
        self.assertEqual(oa_otro[0]["content"], "Qué ves")

        with tempfile.TemporaryDirectory() as t:
            d_dir = Path(t)
            d = {"id": "", "mensajes": list(msgs), "vista": [{"rol": "tu", "texto": "hola"}], "pendiente": None}
            with patch.object(agente, "DIR", d_dir), patch.object(agente, "VISTA", []):
                agente.guardar(d)
            self.assertNotIn("imagen", d["mensajes"][0])

    def test_respaldo_bloquea_secreto(self):
        with tempfile.TemporaryDirectory() as t:
            repo = Path(t) / "repo"
            estado = Path(t) / "estado"
            repo.mkdir()
            estado.mkdir()
            subprocess.run(["git", "init", "-q", str(repo)], check=True)
            subprocess.run(["git", "-C", str(repo), "config", "user.email", "test@example.com"], check=True)
            subprocess.run(["git", "-C", str(repo), "config", "user.name", "Test"], check=True)
            # Token sintético para probar la guardia anti-secretos (armado en runtime)
            falso = "ghp_" + ("A" * 36)
            (repo / "leak.txt").write_text(f"token={falso}\n")
            env = {**os.environ, "ORION_DOTFILES": str(repo), "XDG_STATE_HOME": str(Path(t) / "state"), "PATH": os.environ["PATH"]}
            r = subprocess.run([str(RAIZ / "respaldo/respaldo.sh"), "ahora"], env=env, capture_output=True, text=True)
            self.assertNotEqual(r.returncode, 0)
            self.assertIn("secreto", (r.stdout + r.stderr).lower())
            log = subprocess.run(["git", "-C", str(repo), "status", "--porcelain"], capture_output=True, text=True).stdout
            self.assertIn("?? leak.txt", log)   # quedó destageado (git reset) y sin commit


if __name__ == "__main__":
    unittest.main()
