"""Pruebas unitarias del Estudio de Sistema, Procesos y Servicios (sistema_estudio.py)."""
import importlib.util
import signal
import unittest
from pathlib import Path
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPT = RAIZ / "hypr/.config/hypr/scripts/sistema_estudio.py"

spec = importlib.util.spec_from_file_location("sistema_estudio", SCRIPT)
se = importlib.util.module_from_spec(spec)
spec.loader.exec_module(se)


class SistemaEstudioTest(unittest.TestCase):
    def test_calcular_cpu_pct(self):
        prev = {"cpu": (800, 1000), "cpu0": (400, 500), "cpu1": (400, 500)}
        cur = {"cpu": (850, 1100), "cpu0": (410, 550), "cpu1": (440, 550)}
        total, nucleos = se._calcular_cpu_pct(prev, cur)
        self.assertEqual(total, 50.0)
        self.assertEqual(len(nucleos), 2)
        self.assertEqual(nucleos[0]["pct"], 80.0)
        self.assertEqual(nucleos[1]["pct"], 20.0)

    def test_parsear_procesos_filtra_ordena_y_protege(self):
        raw = "\n".join([
            "1 0 0.1 0.1 10240 Ss systemd /sbin/init",
            "100 1000 25.0 2.0 204800 Rl python3 python3 app.py",
            "200 1000 1.5 10.0 1024000 Sl firefox /usr/lib/firefox/firefox",
            "300 1000 5.0 1.0 50000 Sl Hyprland Hyprland",
        ])
        wins = {200: {"address": "0xabc", "title": "Docs", "class": "firefox"}}
        by_cpu = se.parsear_procesos_ps(raw, uid_actual=1000, ventanas=wins, orden="cpu", solo_usuario=True)
        self.assertEqual([p["pid"] for p in by_cpu], [100, 300, 200])
        self.assertTrue(by_cpu[1]["protegido"])  # Hyprland protegido
        self.assertFalse(by_cpu[2]["protegido"])
        self.assertEqual(by_cpu[2]["ventana"]["address"], "0xabc")

        by_ram = se.parsear_procesos_ps(raw, uid_actual=1000, orden="ram", solo_usuario=False, filtro="fire")
        self.assertEqual([p["pid"] for p in by_ram], [200])

    def test_accion_proceso_guardrails_y_dry_run(self):
        self.assertFalse(se.accion_proceso(1, "terminar", dry_run=True, uid_actual=1000)["ok"])

        with patch.object(se, "_leer_txt", side_effect=lambda p: "Uid:\t0\t0" if "status" in str(p) else "sshd"):
            res_root = se.accion_proceso(99, "terminar", dry_run=True, uid_actual=1000)
        self.assertFalse(res_root["ok"])
        self.assertTrue(res_root["protegido"])

        with patch.object(se, "_leer_txt", side_effect=lambda p: "Uid:\t1000\t1000" if "status" in str(p) else "pipewire"):
            res_crit = se.accion_proceso(101, "matar", dry_run=True, uid_actual=1000)
        self.assertFalse(res_crit["ok"])
        self.assertTrue(res_crit["protegido"])

        with patch.object(se, "_leer_txt", side_effect=lambda p: "Uid:\t1000\t1000" if "status" in str(p) else "python3"), \
             patch.object(se.os, "kill") as mock_kill:
            res_dry = se.accion_proceso(555, "pausar", dry_run=True, uid_actual=1000)
            self.assertTrue(res_dry["ok"])
            mock_kill.assert_not_called()
            res_ok = se.accion_proceso(555, "pausar", dry_run=False, uid_actual=1000)
            self.assertTrue(res_ok["ok"])
            mock_kill.assert_called_once_with(555, signal.SIGSTOP)

    def test_servicios_failed_primero_y_pkexec_cancelado(self):
        raw = "\n".join([
            "aaa.service loaded active running Servicio A",
            "zzz.service loaded failed failed Servicio Fallido",
            "bbb.service loaded inactive dead Servicio Inactivo",
        ])
        svcs = se.parsear_servicios(raw, "system")
        self.assertEqual(svcs[0]["unit"], "zzz.service")
        self.assertTrue(svcs[0]["failed"])

        self.assertFalse(se.cmd_servicio_log("system", "bad;rm -rf /")["ok"])
        with patch.object(se.shutil, "which", return_value="/usr/bin/pkexec"), \
             patch.object(se, "_run", return_value=(126, "", "Dismissed")):
            res = se.cmd_servicio_accion("system", "nginx.service", "restart")
        self.assertFalse(res["ok"])
        self.assertTrue(res["cancelado"])

    def test_parsear_blame(self):
        raw = "5.524s dev-nvme.device\n1.2s NetworkManager.service\n350ms dbus.service\n"
        blame = se.parsear_blame(raw)
        self.assertEqual(blame[0]["unit"], "dev-nvme.device")
        self.assertEqual(blame[0]["pct"], 100.0)
        self.assertEqual(blame[-1]["ms"], 350.0)


if __name__ == "__main__":
    unittest.main()
