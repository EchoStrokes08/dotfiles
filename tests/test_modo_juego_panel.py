"""Pruebas del backend Modo Juego (modo_juego.py) y su integración con juego-fsr.sh."""
import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPT = RAIZ / "hypr/.config/hypr/scripts/modo_juego.py"
FSR = RAIZ / "hypr/.config/hypr/scripts/juego-fsr.sh"

spec = importlib.util.spec_from_file_location("modo_juego", SCRIPT)
mj = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mj)


class ModoJuegoBackendTest(unittest.TestCase):
    def test_clasificacion_y_proteccion_estricta(self):
        self.assertEqual(mj._clasificar_proceso("QtWebEngineProc", "/app/zapzap", ""), ("zapzap", "ZapZap (WhatsApp)"))
        self.assertEqual(mj._clasificar_proceso("opera", "opera-gx", ""), ("opera", "Opera GX"))
        self.assertEqual(mj._clasificar_proceso("steamwebhelper", "", ""), ("steamwebhelper", "Steam WebHelper"))
        for prot in ("Hyprland", "qs", "pipewire", "systemd", "steam", "steamwebhelper",
                     "gameoverlayui", "srt-client-cont", "pv-adverb", "gamescope", "wineserver",
                     "xdg-desktop-por", "easyeffects", "python3", "sober", "GeometryDash.exe"):
            self.assertTrue(mj._es_protegido(prot.lower(), prot), prot)
        ok, msg = mj._pausar_grupo({"id": "hyprland", "nombre": "Hyprland", "protegido": True, "pids": [1]})
        self.assertFalse(ok)
        self.assertIn("protegido", msg)
        grupo_wh = {"id": "steamwebhelper", "nombre": "Steam WebHelper", "protegido": True, "puede_cerrar": False, "pids": [1], "ram_mb": 1600, "vram_mb": 270, "pausado": False}
        ok_wh_p, msg_wh_p = mj._pausar_grupo(grupo_wh)
        self.assertFalse(ok_wh_p)
        self.assertIn("protegido", msg_wh_p)
        ok2, msg2 = mj._cerrar_grupo(grupo_wh)
        self.assertFalse(ok2)
        self.assertIn("protegido", msg2)
        cerrables, pausables_extra, _ = mj._apps_cerrables_auto([grupo_wh])
        self.assertEqual(cerrables, [])
        self.assertEqual(pausables_extra, [])

    def test_aviso_inicio_json_y_desactivar_restaura_automatico(self):
        r = subprocess.run(["python3", str(SCRIPT), "aviso-inicio"], capture_output=True, text=True, timeout=10)
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        for clave in ("juego_nombre", "cerrables", "pausables_extra", "total_ram_mb", "total_vram_mb"):
            self.assertIn(clave, d)
        ids = {g["id"] for g in d["cerrables"]}
        ids_extra = {g["id"] for g in d["pausables_extra"]}
        for prohibido in ("hyprland", "qs", "xdg-desktop-por", "easyeffects", "python3", "agy", "kitty", "steamwebhelper"):
            self.assertNotIn(prohibido, ids)
        self.assertNotIn("steamwebhelper", ids_extra)

        llamadas = []
        with patch.object(mj, "_hay_ventanas_juego", return_value=False), \
             patch.object(mj, "_hypr_juego", side_effect=lambda m: llamadas.append(m)), \
             patch.object(mj, "_energia_script"), \
             patch.object(mj, "_reanudar_todos", return_value=0), \
             patch.object(mj, "_estado_completo", return_value={"ok": True}), \
             patch("sys.argv", [str(SCRIPT), "desactivar"]):
            self.assertEqual(mj.main(), 0)
        with patch.object(mj, "_hay_ventanas_juego", return_value=False), \
             patch.object(mj, "_hypr_juego", side_effect=lambda m: llamadas.append(m)), \
             patch.object(mj, "_energia_script"), \
             patch.object(mj, "_reanudar_todos", return_value=0), \
             patch.object(mj, "_estado_completo", return_value={"ok": True}), \
             patch("sys.argv", [str(SCRIPT), "restaurar"]):
            self.assertEqual(mj.main(), 0)
        self.assertEqual(llamadas, ["automatico", "automatico"])

    def test_prefs_globales_y_validacion(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = {"XDG_CONFIG_HOME": tmp, "XDG_RUNTIME_DIR": tmp}
            with patch.dict(os.environ, env):
                prefs = mj.guardar_prefs({
                    "AUTO_CONGELAR_NAVEGADORES": "1",
                    "FSR_RES": "960x540",
                    "FSR_OVERLAY": "0",
                    "FSR_FPS": "40",
                })
                self.assertEqual(prefs["AUTO_CONGELAR_NAVEGADORES"], "1")
                self.assertEqual(mj.cargar_prefs()["FSR_RES"], "960x540")
                env_txt = (Path(tmp) / "orion/modo-juego.env").read_text()
                self.assertIn("FSR_RES=960x540", env_txt)
                self.assertIn("AUTO_CONGELAR_NAVEGADORES=1", env_txt)
                with self.assertRaises(ValueError):
                    mj.guardar_prefs({"FSR_RES": "invalida"})
                with self.assertRaises(ValueError):
                    mj.guardar_prefs({"CLAVE_FALSA": "1"})

    def test_juego_fsr_lee_perfil_global_y_por_juego(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            cfg = base / "orion"
            juegos_dir = cfg / "juegos"
            juegos_dir.mkdir(parents=True)
            (cfg / "modo-juego.env").write_text("FSR_RES=960x540\nFSR_OVERLAY=0\n")
            (juegos_dir / "1426210.env").write_text("FSR_RES=1024x576\nFSR_FPS=40\n")

            bin_dir = base / "bin"
            bin_dir.mkdir()
            salida = base / "args.txt"
            gs = bin_dir / "gamescope"
            gs.write_text('#!/usr/bin/env bash\nprintf "%s\\n" "$@" > "$SALIDA"\n')
            gs.chmod(0o755)
            hc = bin_dir / "hyprctl"
            hc.write_text('#!/usr/bin/env bash\necho \'[{"focused": true, "width": 1920, "height": 1080, "vrr": false}]\'\n')
            hc.chmod(0o755)

            env_base = {
                **os.environ,
                "PATH": f"{bin_dir}:{os.environ['PATH']}",
                "XDG_CONFIG_HOME": tmp,
                "SALIDA": str(salida),
            }
            env_base.pop("FSR_RES", None)
            env_base.pop("FSR_FPS", None)
            env_base.pop("FSR_OVERLAY", None)

            # Sin SteamAppId -> usa perfil global 960x540
            r1 = subprocess.run(["bash", str(FSR), "juego"], env={**env_base, "FSR_RT": "0"}, capture_output=True, timeout=5)
            self.assertEqual(r1.returncode, 0)
            a1 = salida.read_text().splitlines()
            self.assertEqual(a1[:4], ["-w", "960", "-h", "540"])

            # Con SteamAppId 1426210 -> usa perfil específico 1024x576 y -r 40
            r2 = subprocess.run(["bash", str(FSR), "juego"], env={**env_base, "SteamAppId": "1426210", "FSR_RT": "0"}, capture_output=True, timeout=5)
            self.assertEqual(r2.returncode, 0)
            a2 = salida.read_text().splitlines()
            self.assertEqual(a2[:4], ["-w", "1024", "-h", "576"])
            self.assertIn("-r", a2)
            self.assertIn("40", a2)

    def test_estado_real_json_valido(self):
        r = subprocess.run(["python3", str(SCRIPT), "estado"], capture_output=True, text=True, timeout=10)
        self.assertEqual(r.returncode, 0, r.stderr)
        d = json.loads(r.stdout)
        for clave in ("modo_juego", "energia", "hardware", "salud", "procesos", "resumen_procesos", "juegos", "prefs"):
            self.assertIn(clave, d)


if __name__ == "__main__":
    unittest.main()
