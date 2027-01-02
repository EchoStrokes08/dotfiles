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

    def test_zapzap_y_flatpak_no_se_contaminan_por_bwrap_ni_python(self):
        self.assertFalse(mj._es_protegido("zapzap", "bwrap"))
        self.assertFalse(mj._es_protegido("zapzap", "python"))
        self.assertFalse(mj._es_protegido("zapzap", "python3"))
        self.assertFalse(mj._es_protegido("zapzap", "flatpak"))
        self.assertFalse(mj._es_protegido("zapzap", "xdg-dbus-proxy"))
        self.assertFalse(mj._es_protegido("flatpak:org.telegram.desktop", "bwrap"))
        self.assertFalse(mj._es_protegido("flatpak:org.telegram.desktop", "python3"))
        self.assertTrue(mj._es_protegido("bwrap", "bwrap"))
        self.assertTrue(mj._es_protegido("python3", "python3"))
        self.assertTrue(mj._es_protegido("python", "python"))
        self.assertTrue(mj._es_protegido("flatpak", "flatpak"))
        self.assertTrue(mj._es_protegido("hyprland", "bwrap"))
        self.assertEqual(
            mj._clasificar_proceso("bwrap", "bwrap --args 77 -- zapzap", "0::/user.slice/app-flatpak-com.rtosta.zapzap-123.scope"),
            ("zapzap", "ZapZap (WhatsApp)"),
        )
        self.assertEqual(
            mj._clasificar_proceso("Telegram", "", "0::/user.slice/app-flatpak-org.telegram.desktop-456.scope"),
            ("telegram", "Telegram"),
        )
        self.assertEqual(
            mj._clasificar_proceso("app-bin", "", "0::/user.slice/app-flatpak-io.github.example_app-789.scope"),
            ("flatpak:io.github.example_app", "Example App"),
        )

    def test_scopes_multiples_flatpak_y_cierre_forzado(self):
        salida_units = "\n".join([
            "app-flatpak-com.rtosta.zapzap-111.scope loaded active running zapzap",
            "app-flatpak-com.rtosta.zapzap-222.scope loaded active running webengine",
            "app-flatpak-com.spotify.Client-333.scope loaded active running spotify",
            "app-flatpak-org.vinegarhq.Sober-444.scope loaded active running sober",
            "app-discord-555.scope loaded active running discord",
        ])
        with patch.object(mj, "_run_cmd", return_value=(0, salida_units)):
            scopes = mj._scopes_usuario()
        self.assertEqual(scopes["zapzap"], [
            "app-flatpak-com.rtosta.zapzap-111.scope",
            "app-flatpak-com.rtosta.zapzap-222.scope",
        ])
        self.assertEqual(scopes["spotify"], ["app-flatpak-com.spotify.Client-333.scope"])
        self.assertEqual(scopes["vesktop"], ["app-discord-555.scope"])
        self.assertNotIn("flatpak:org.vinegarhq.sober", scopes)

        grupo = {
            "id": "zapzap",
            "nombre": "ZapZap (WhatsApp)",
            "protegido": False,
            "puede_cerrar": True,
            "pausado": False,
            "pids": [1010, 1020],
            "scopes": [
                "app-flatpak-com.rtosta.zapzap-111.scope",
                "app-flatpak-com.rtosta.zapzap-222.scope",
            ],
            "scope": "app-flatpak-com.rtosta.zapzap-111.scope",
            "servicio": "",
            "flatpak_id": "com.rtosta.zapzap",
        }
        cmds = []
        seniales = []

        def fake_run(cmd, timeout=3.0):
            cmds.append(cmd)
            return 0, ""

        with patch.object(mj, "_run_cmd", side_effect=fake_run), \
             patch.object(mj.os, "kill", side_effect=lambda pid, sig: seniales.append((pid, sig))), \
             patch.object(mj, "_esperar_salida", side_effect=[[1010], []]), \
             patch.object(mj.shutil, "which", return_value="/usr/bin/flatpak"):
            ok, msg = mj._cerrar_grupo(grupo, forzar=True)

        self.assertTrue(ok)
        self.assertIn("forzado", msg)
        self.assertIn(["systemctl", "--user", "stop", "app-flatpak-com.rtosta.zapzap-111.scope"], cmds)
        self.assertIn(["systemctl", "--user", "stop", "app-flatpak-com.rtosta.zapzap-222.scope"], cmds)
        self.assertIn(["flatpak", "kill", "com.rtosta.zapzap"], cmds)
        self.assertIn((1010, mj.signal.SIGKILL), seniales)
        self.assertIn((1020, mj.signal.SIGKILL), seniales)

    def test_solo_manual_excluido_de_auto_pero_cerrable_manualmente(self):
        procesos = [
            {
                "id": "kitty", "nombre": "Kitty", "protegido": False, "solo_manual": True,
                "puede_cerrar": True, "pausado": False, "pids": [200], "ram_mb": 300, "vram_mb": 50,
            },
            {
                "id": "agy", "nombre": "Antigravity", "protegido": False, "solo_manual": True,
                "puede_cerrar": True, "pausado": False, "pids": [201], "ram_mb": 400, "vram_mb": 0,
            },
            {
                "id": "kdeconnectd", "nombre": "KDE Connect", "protegido": False, "solo_manual": True,
                "puede_cerrar": True, "pausado": False, "pids": [202], "ram_mb": 90, "vram_mb": 0,
            },
            {
                "id": "syncthing", "nombre": "Syncthing", "protegido": False, "solo_manual": True,
                "puede_cerrar": True, "pausado": False, "pids": [203], "ram_mb": 80, "vram_mb": 0,
                "servicio": "syncthing.service",
            },
            {
                "id": "zapzap", "nombre": "ZapZap (WhatsApp)", "protegido": False, "solo_manual": False,
                "puede_cerrar": True, "pausado": False, "pids": [204], "ram_mb": 1600, "vram_mb": 70,
            },
        ]
        cerrables, _, _ = mj._apps_cerrables_auto(procesos)
        self.assertEqual([g["id"] for g in cerrables], ["zapzap"])

        # Cierre manual sí permitido para solo_manual
        with patch.object(mj, "_run_cmd", return_value=(0, "")), \
             patch.object(mj.os, "kill"), \
             patch.object(mj, "_esperar_salida", return_value=[]):
            ok, msg = mj._cerrar_grupo(procesos[0])
            self.assertTrue(ok)
            self.assertIn("Kitty", msg)

    def test_cerrar_pesados_y_cerrar_lote(self):
        fake_procs = [
            {
                "id": "zapzap", "nombre": "ZapZap (WhatsApp)", "protegido": False, "solo_manual": False,
                "recomendado": True, "puede_cerrar": True, "pausado": False, "ram_mb": 1500, "vram_mb": 60, "pids": [1],
            },
            {
                "id": "kitty", "nombre": "Kitty", "protegido": False, "solo_manual": True,
                "recomendado": False, "puede_cerrar": True, "pausado": False, "ram_mb": 200, "vram_mb": 20, "pids": [2],
            },
            {
                "id": "hyprland", "nombre": "Hyprland", "protegido": True, "solo_manual": False,
                "recomendado": False, "puede_cerrar": False, "pausado": False, "ram_mb": 150, "vram_mb": 300, "pids": [3],
            },
        ]
        cerrados_calls = []

        def fake_cerrar(g, forzar=False):
            if g["protegido"] or not g.get("puede_cerrar", True):
                return False, "protegido"
            cerrados_calls.append((g["id"], forzar))
            return True, f"{g['nombre']} cerrado"

        with patch.object(mj, "listar_procesos", return_value=(fake_procs, {})), \
             patch.object(mj, "_audio_reproduciendo", return_value=False), \
             patch.object(mj, "_cerrar_grupo", side_effect=fake_cerrar), \
             patch.object(mj, "_estado_completo", side_effect=lambda msg="": {"mensaje": msg}), \
             patch("sys.argv", [str(SCRIPT), "cerrar-pesados"]):
            self.assertEqual(mj.main(), 0)
        self.assertEqual(cerrados_calls, [("zapzap", False)])

        cerrados_calls.clear()
        with patch.object(mj, "listar_procesos", return_value=(fake_procs, {})), \
             patch.object(mj, "_cerrar_grupo", side_effect=fake_cerrar), \
             patch.object(mj, "_estado_completo", side_effect=lambda msg="": {"mensaje": msg}), \
             patch("sys.argv", [str(SCRIPT), "cerrar-lote", "zapzap", "kitty", "hyprland", "--forzar"]):
            self.assertEqual(mj.main(), 0)
        self.assertEqual(cerrados_calls, [("zapzap", True), ("kitty", True)])


if __name__ == "__main__":
    unittest.main()
