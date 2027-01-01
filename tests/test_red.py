"""Pruebas unitarias del Estudio de Red (red_estudio.py) con mocks y fixtures sin tocar la red real."""
import importlib.util
import signal
import unittest
from pathlib import Path
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPT = RAIZ / "hypr/.config/hypr/scripts/red_estudio.py"

spec = importlib.util.spec_from_file_location("red_estudio", SCRIPT)
re_mod = importlib.util.module_from_spec(spec)
spec.loader.exec_module(re_mod)


class RedEstudioTest(unittest.TestCase):
    def test_parsear_wifi_deduplica_y_ordena(self):
        raw = "\n".join([
            " :Casa\\:5G:AA\\:BB\\:CC\\:DD\\:EE\\:01:60:5180 MHz:WPA2",
            "*:Casa\\:5G:AA\\:BB\\:CC\\:DD\\:EE\\:02:82:5200 MHz:WPA2",
            " :CafeGratis:11\\:22\\:33\\:44\\:55\\:66:45:2437 MHz:",
            " :Oficina:77\\:88\\:99\\:AA\\:BB\\:CC:70:2412 MHz:WPA2 WPA3",
        ])
        redes = re_mod.parsear_wifi_nmcli(raw, conocidas={"Oficina"})
        self.assertEqual([r["ssid"] for r in redes], ["Casa:5G", "Oficina", "CafeGratis"])
        self.assertTrue(redes[0]["en_uso"])
        self.assertEqual(redes[0]["banda"], "5 GHz")
        self.assertEqual(redes[0]["senal"], 82)
        self.assertTrue(redes[1]["conocida"])
        self.assertEqual(redes[1]["banda"], "2.4 GHz")
        self.assertTrue(redes[2]["abierta"])

    def test_parsear_bt_devices(self):
        raw = "\n".join([
            "Device AA:BB:CC:DD:EE:FF Audifonos Pro",
            "Device AA:BB:CC:DD:EE:FF Duplicado",
            "Device 11:22:33:44:55:66 Mouse BT",
        ])
        devs = re_mod.parsear_bt_devices(raw)
        self.assertEqual(len(devs), 2)
        self.assertEqual(devs[0]["mac"], "AA:BB:CC:DD:EE:FF")

    def test_parsear_puertos_ss_y_guardrails(self):
        raw_ss = "\n".join([
            'tcp LISTEN 0 511 127.0.0.1:5173 0.0.0.0:* users:(("node",pid=4242,fd=20))',
            'tcp LISTEN 0 128 0.0.0.0:22 0.0.0.0:* users:(("sshd",pid=500,fd=3))',
            'udp UNCONN 0 0 127.0.0.53%lo:53 0.0.0.0:*',
        ])
        with patch.object(re_mod, "_uid_y_cmd_de_pid", side_effect=lambda pid: (1000, "node vite") if pid == 4242 else (0, "/usr/bin/sshd")):
            puertos = re_mod.parsear_puertos_ss(raw_ss, uid_actual=1000)
        self.assertEqual(len(puertos), 3)
        node = next(p for p in puertos if p["puerto"] == 5173)
        self.assertTrue(node["puede_terminar"])
        self.assertTrue(node["es_http"])
        self.assertEqual(node["url"], "http://127.0.0.1:5173")
        sshd = next(p for p in puertos if p["puerto"] == 22)
        self.assertFalse(sshd["puede_terminar"])
        self.assertTrue(sshd["protegido"])

    def test_matar_proceso_puerto_protege_root_y_criticos(self):
        res_pid1 = re_mod.matar_proceso_puerto(1, dry_run=True, uid_actual=1000)
        self.assertFalse(res_pid1["ok"])
        self.assertTrue(res_pid1["protegida"] if "protegida" in res_pid1 else res_pid1["protegido"])

        with patch.object(re_mod, "_uid_y_cmd_de_pid", return_value=(0, "sshd")), \
             patch.object(re_mod.Path, "read_text", return_value="sshd\n"):
            res_root = re_mod.matar_proceso_puerto(999, dry_run=True, uid_actual=1000)
        self.assertFalse(res_root["ok"])
        self.assertTrue(res_root["protegido"])

        with patch.object(re_mod, "_uid_y_cmd_de_pid", return_value=(1000, "Hyprland")), \
             patch.object(re_mod.Path, "read_text", return_value="Hyprland\n"):
            res_crit = re_mod.matar_proceso_puerto(1234, dry_run=True, uid_actual=1000)
        self.assertFalse(res_crit["ok"])
        self.assertTrue(res_crit["protegido"])

        with patch.object(re_mod, "_uid_y_cmd_de_pid", return_value=(1000, "python3 -m http.server")), \
             patch.object(re_mod.Path, "read_text", return_value="python3\n"), \
             patch.object(re_mod.os, "kill") as mock_kill:
            res_dry = re_mod.matar_proceso_puerto(5555, force=False, dry_run=True, uid_actual=1000)
            self.assertTrue(res_dry["ok"])
            self.assertTrue(res_dry["dry_run"])
            mock_kill.assert_not_called()

            res_sig = re_mod.matar_proceso_puerto(5555, force=True, dry_run=False, uid_actual=1000)
            self.assertTrue(res_sig["ok"])
            mock_kill.assert_called_once_with(5555, signal.SIGKILL)

    def test_validacion_mac_y_toggle_mocked(self):
        self.assertFalse(re_mod.cmd_bt_accion("conectar", "INVALIDA")["ok"])
        with patch.object(re_mod, "_run", return_value=(0, "", "")) as mock_run:
            r = re_mod.cmd_avion_toggle("on")
            self.assertTrue(r["ok"])
            mock_run.assert_called_once_with(["nmcli", "radio", "all", "off"], timeout=5.0)

    def test_diagnostico_con_mocks(self):
        with patch.object(re_mod, "_interfaz_activa_y_gateway", return_value=("wlan0", "wifi", "192.168.1.5", "192.168.1.1")), \
             patch.object(re_mod, "_vpn_estado", return_value={"activa": False, "activos": [], "perfiles": [], "tailscale": None}), \
             patch.object(re_mod, "_leer_dns", return_value=["1.1.1.1"]), \
             patch.object(re_mod, "_ping_host", return_value={"host": "192.168.1.1", "ok": True, "ms": 2.4}), \
             patch.object(re_mod.socket, "getaddrinfo", return_value=[]):
            diag = re_mod.cmd_diagnostico()
        self.assertTrue(diag["ok"])
        self.assertIn("wlan0", diag["resumen_texto"])
        self.assertEqual(len(diag["pruebas"]), 3)


if __name__ == "__main__":
    unittest.main()
