"""Pruebas unitarias para la configuración de descargas máximas en Steam y Heroic."""
import argparse
import importlib.util
import io
import json
import os
from contextlib import redirect_stdout
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

RUTA = Path(__file__).resolve().parents[1] / "potencia/configurar-descargas.py"
spec = importlib.util.spec_from_file_location("configurar_descargas", RUTA)
desc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(desc)


def _args(simular=False, automatico=False):
    return argparse.Namespace(simular=simular, automatico=automatico)


class DescargasJuegosTest(unittest.TestCase):
    def test_steam_dev_crea_desde_cero_preserva_y_es_idempotente(self):
        nuevo = desc.actualizar_steam_dev("")
        self.assertTrue(nuevo.startswith("# Optimización"))
        for clave, valor in desc.STEAM_DEV_AJUSTES.items():
            self.assertIn(f"{clave} {valor}\n", nuevo)
        self.assertEqual(desc.actualizar_steam_dev(nuevo), nuevo)

        previo = (
            "# comentario propio\n"
            "@cMaxInitialDownloadSources 4\n"
            "@nMiAjustePropio 42\n"
        )
        actualizado = desc.actualizar_steam_dev(previo)
        self.assertIn("# comentario propio\n", actualizado)
        self.assertIn("@nMiAjustePropio 42\n", actualizado)
        self.assertIn("@cMaxInitialDownloadSources 15\n", actualizado)
        self.assertNotIn("@cMaxInitialDownloadSources 4\n", actualizado)
        for clave, valor in desc.STEAM_DEV_AJUSTES.items():
            self.assertIn(f"{clave} {valor}\n", actualizado)
        self.assertEqual(desc.actualizar_steam_dev(actualizado), actualizado)

    def test_config_vdf_con_saltos_literales_y_reemplazo_quirurgico(self):
        vdf = (
            '"InstallConfigStore"\n'
            '{\n'
            '\t"Software"\n'
            '\t{\n'
            '\t\t"Valve"\n'
            '\t\t{\n'
            '\t\t\t"Steam"\n'
            '\t\t\t{\n'
            '\t\t\t\t"AutoUpdateWindowEnabled"\t\t"1"\n'
            '\t\t\t\t"DownloadThrottleKbps"\t\t"5000"\n'
            '\t\t\t\t"CellIDServerOverride"\t\t"119"\n'
            '\t\t\t}\n'
            '\t\t}\n'
            '\t}\n'
            '\t"SDL_GamepadBind"\t\t"03000000,Steam,\n'
            '03000000,Other,"\n'
            '}\n'
        )
        nuevo = desc.limpiar_limites_steam_vdf(vdf)
        self.assertIn('"AutoUpdateWindowEnabled"\t\t"0"', nuevo)
        self.assertIn('"DownloadThrottleKbps"\t\t"0"', nuevo)
        self.assertIn('"CellIDServerOverride"\t\t"119"', nuevo)
        self.assertIn('"03000000,Steam,\n03000000,Other,"', nuevo)
        self.assertEqual(desc.limpiar_limites_steam_vdf(nuevo), nuevo)

    def test_steam_abierto_escribe_steam_dev_pero_no_toca_config_vdf(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            steam = home / ".local/share/Steam"
            config_vdf = steam / "config/config.vdf"
            config_vdf.parent.mkdir(parents=True)
            original_vdf = (
                '"InstallConfigStore" { "Software" { "Valve" { "Steam" {\n'
                '"DownloadThrottleKbps" "2048"\n'
                '} } } }\n'
            )
            config_vdf.write_text(original_vdf, encoding="utf-8")

            def fake_abierto(nombre):
                return nombre == "steam"

            with patch.object(desc.Path, "home", return_value=home), \
                 patch.object(desc, "proceso_abierto", side_effect=fake_abierto), \
                 redirect_stdout(io.StringIO()):
                desc.aplicar(_args())

            self.assertTrue((steam / "steam_dev.cfg").is_file())
            self.assertEqual(config_vdf.read_text(encoding="utf-8"), original_vdf)

    def test_heroic_no_crea_config_json_si_no_existe_y_respeta_heroic_abierto(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            heroic = home / ".config/heroic"
            heroic.mkdir(parents=True)

            with patch.object(desc.Path, "home", return_value=home), \
                 patch.object(desc, "proceso_abierto", return_value=False), \
                 redirect_stdout(io.StringIO()):
                desc.aplicar(_args())

            self.assertFalse((heroic / "config.json").exists())
            ini = heroic / "legendaryConfig/legendary/config.ini"
            self.assertTrue(ini.is_file())
            contenido_ini = ini.read_text(encoding="utf-8")
            self.assertIn("max_workers = 16", contenido_ini)
            self.assertIn("max_memory = 4096", contenido_ini)

            config_json = heroic / "config.json"
            original_json = json.dumps({
                "language": "es",
                "defaultSettings": {"maxWorkers": 2, "autoUpdateGames": True},
            }, indent=2) + "\n"
            config_json.write_text(original_json, encoding="utf-8")

            # Con Heroic abierto no se toca config.json
            with patch.object(desc.Path, "home", return_value=home), \
                 patch.object(desc, "proceso_abierto", side_effect=lambda n: n == "heroic"), \
                 redirect_stdout(io.StringIO()):
                desc.aplicar(_args())
            self.assertEqual(config_json.read_text(encoding="utf-8"), original_json)

            # Con Heroic cerrado actualiza maxWorkers a 0 preservando el resto
            with patch.object(desc.Path, "home", return_value=home), \
                 patch.object(desc, "proceso_abierto", return_value=False), \
                 redirect_stdout(io.StringIO()):
                desc.aplicar(_args())
            datos = json.loads(config_json.read_text(encoding="utf-8"))
            self.assertEqual(datos["language"], "es")
            self.assertTrue(datos["defaultSettings"]["autoUpdateGames"])
            self.assertEqual(datos["defaultSettings"]["maxWorkers"], 0)
            self.assertEqual(type(datos["defaultSettings"]["maxWorkers"]), int)

    def test_heroic_no_pre_crea_directorio_inexistente(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            with patch.object(desc.Path, "home", return_value=home), \
                 patch.object(desc, "proceso_abierto", return_value=False), \
                 redirect_stdout(io.StringIO()):
                desc.aplicar(_args())
            self.assertFalse((home / ".config/heroic").exists())
            self.assertFalse((home / ".var/app/com.heroicgameslauncher.hgl/config/heroic").exists())

    def test_legendary_ini_sin_duplicar_seccion_y_preservando_otras(self):
        previo = (
            "[default]\n"
            "log_level = info\n\n"
            "[legendary]\n"
            "max_workers = 4\n"
            "egl_sync = true\n"
        )
        nuevo = desc.actualizar_legendary_ini(previo)
        self.assertEqual(nuevo.lower().count("[legendary]"), 1)
        self.assertIn("[legendary]\n", nuevo)
        self.assertIn("log_level = info\n", nuevo)
        self.assertIn("egl_sync = true\n", nuevo)
        self.assertIn("max_workers = 16\n", nuevo)
        self.assertIn("max_memory = 4096\n", nuevo)
        self.assertEqual(desc.actualizar_legendary_ini(nuevo), nuevo)

    def test_idempotencia_global_sin_reescrituras_ni_respaldos_extra(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            steam = home / ".local/share/Steam"
            config_vdf = steam / "config/config.vdf"
            config_vdf.parent.mkdir(parents=True)
            config_vdf.write_text(
                '"InstallConfigStore" { "Software" { "Valve" { "Steam" {\n'
                '"DownloadThrottleKbps" "1000"\n'
                '} } } }\n',
                encoding="utf-8",
            )
            heroic = home / ".config/heroic"
            heroic.mkdir(parents=True)
            config_json = heroic / "config.json"
            config_json.write_text('{"defaultSettings": {"maxWorkers": 4}}\n', encoding="utf-8")

            with patch.object(desc.Path, "home", return_value=home), \
                 patch.object(desc, "proceso_abierto", return_value=False), \
                 redirect_stdout(io.StringIO()):
                desc.aplicar(_args())
                rutas = [
                    steam / "steam_dev.cfg",
                    config_vdf,
                    config_json,
                    heroic / "legendaryConfig/legendary/config.ini",
                ]
                mtimes = {r: r.stat().st_mtime_ns for r in rutas}
                respaldos_vdf = list(config_vdf.parent.glob("*.antes-descargas-*"))
                respaldos_json = list(config_json.parent.glob("*.antes-descargas-*"))
                self.assertEqual(len(respaldos_vdf), 1)
                self.assertEqual(len(respaldos_json), 1)

                desc.aplicar(_args())
                self.assertEqual({r: r.stat().st_mtime_ns for r in rutas}, mtimes)
                self.assertEqual(list(config_vdf.parent.glob("*.antes-descargas-*")), respaldos_vdf)
                self.assertEqual(list(config_json.parent.glob("*.antes-descargas-*")), respaldos_json)

    def test_deduplicacion_de_symlinks_steam(self):
        with tempfile.TemporaryDirectory() as tmp:
            home = Path(tmp)
            real = home / ".local/share/Steam"
            real.mkdir(parents=True)
            enlace = home / ".steam/steam"
            enlace.parent.mkdir(parents=True)
            os.symlink(real, enlace)
            raices = desc.raices_steam(home)
            self.assertEqual(len(raices), 1)
            self.assertEqual(raices[0].resolve(), real.resolve())


if __name__ == "__main__":
    unittest.main()
