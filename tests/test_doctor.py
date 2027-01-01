"""Pruebas unitarias de Orion Doctor (orion_doctor.py) con mocks y directorios temporales."""
import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPT = RAIZ / "hypr/.config/hypr/scripts/orion_doctor.py"

spec = importlib.util.spec_from_file_location("orion_doctor", SCRIPT)
od = importlib.util.module_from_spec(spec)
spec.loader.exec_module(od)


class OrionDoctorTest(unittest.TestCase):
    def test_symlinks_ignora_singleton_y_detecta_rotos(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            (base / "SingletonLock").symlink_to("/no/existe/lock")
            roto = base / "enlace_roto"
            roto.symlink_to("/no/existe/real")
            res = od.check_symlinks(roots=[base])
        self.assertEqual(res["estado"], "Aviso")
        self.assertIn("enlace_roto", res["detalle"])
        self.assertNotIn("SingletonLock", res["detalle"])

    def test_consistencia_atajos(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            shell = base / "shell.qml"
            lua = base / "atajos.lua"
            md = base / "atajos.md"
            shell.write_text('IpcHandler { target: "red" }\n')
            lua.write_text('{ mod .. " + CTRL + R", exec("qs ipc call red toggle") }\n')
            estrellas = "\n".join(f"| ★ `SUPER+{i}` | x |" for i in range(15))
            md.write_text(f"{estrellas}\n| `SUPER+CTRL+R` | Red |\n")
            res_ok = od.check_consistencia_atajos(shell, lua, md)
            self.assertEqual(res_ok["estado"], "OK")

            lua.write_text('{ mod .. " + CTRL + Z", exec("qs ipc call fantasma toggle") }\n')
            res_warn = od.check_consistencia_atajos(shell, lua, md)
            self.assertEqual(res_warn["estado"], "Aviso")
            self.assertIn("fantasma", res_warn["resumen"])

    def test_ejecutar_doctor_json_y_terminal(self):
        ok_chk = lambda cid, nom: od._check(cid, nom, "OK", "Todo bien")
        with patch.object(od, "check_hyprland", return_value=ok_chk("hyprland", "Hyprland")), \
             patch.object(od, "check_symlinks", return_value=ok_chk("symlinks", "Symlinks")), \
             patch.object(od, "check_systemd", return_value=ok_chk("systemd", "Systemd")), \
             patch.object(od, "check_huerfanos", return_value=ok_chk("huerfanos", "Huérfanos")), \
             patch.object(od, "check_disco_y_ram", return_value=ok_chk("recursos", "Recursos")), \
             patch.object(od, "check_consistencia_atajos", return_value=ok_chk("atajos", "Atajos")), \
             patch.object(od, "check_paquetes", return_value=ok_chk("paquetes", "Paquetes")):
            res = od.ejecutar_doctor()
        self.assertTrue(res["ok"])
        self.assertEqual(res["estado"], "OK")
        self.assertLess(res["duracion_ms"], 3000)
        # Serializable a JSON y legible en terminal
        self.assertIn('"estado": "OK"', json.dumps(res))
        texto = od.formatear_terminal(res)
        self.assertIn("Orion Doctor", texto)
        self.assertIn("[OK     ]", texto)


if __name__ == "__main__":
    unittest.main()
