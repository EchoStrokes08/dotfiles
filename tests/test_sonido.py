"""Pruebas del backend Estudio de Audio (audio_estudio.py) y verificación en vivo de PipeWire."""
import importlib.util
import io
import json
import struct
import subprocess
import unittest
import wave
from pathlib import Path
from unittest.mock import patch

RAIZ = Path(__file__).resolve().parents[1]
SCRIPT = RAIZ / "hypr/.config/hypr/scripts/audio_estudio.py"

spec = importlib.util.spec_from_file_location("audio_estudio", SCRIPT)
ae = importlib.util.module_from_spec(spec)
spec.loader.exec_module(ae)


def _sample_fixtures():
    sinks = [
        {
            "index": 10,
            "name": "alsa_output.pci-0000_04_00.6.analog-stereo",
            "description": "Audio Interno Estéreo analógico",
            "state": "IDLE",
            "mute": False,
            "volume": {
                "front-left": {"value": 65536, "value_percent": "100%"},
                "front-right": {"value": 65536, "value_percent": "100%"},
            },
            "balance": 0.0,
            "sample_specification": "s32le 2ch 48000Hz",
            "active_port": "analog-output-speaker",
            "ports": [
                {"name": "analog-output-speaker", "description": "Altavoces", "availability": "availability unknown"},
                {"name": "analog-output-headphones", "description": "Auriculares", "availability": "not available"},
            ],
            "properties": {"device.name": "alsa_card.pci-0000_04_00.6", "device.bus": "pci"},
        },
        {
            "index": 20,
            "name": "easyeffects_sink",
            "description": "Easy Effects Sink",
            "state": "RUNNING",
            "mute": False,
            "volume": {
                "front-left": {"value": 65536, "value_percent": "100%"},
                "front-right": {"value": 65536, "value_percent": "100%"},
            },
            "properties": {"node.virtual": "true", "factory.name": "support.null-audio-sink"},
        },
        {
            "index": 30,
            "name": "bluez_output.AA_BB_CC_DD_EE_FF.1",
            "description": "Audífonos Prueba",
            "state": "RUNNING",
            "mute": False,
            "volume": {
                "front-left": {"value": 32768, "value_percent": "50%"},
                "front-right": {"value": 32768, "value_percent": "50%"},
            },
            "balance": 0.0,
            "sample_specification": "s16le 2ch 48000Hz",
            "active_port": "headset-output",
            "ports": [{"name": "headset-output", "description": "Auriculares", "availability": "available"}],
            "properties": {
                "device.name": "bluez_card.AA_BB_CC_DD_EE_FF",
                "device.bus": "bluetooth",
                "api.bluez5.address": "AA:BB:CC:DD:EE:FF",
                "api.bluez5.codec": "aac",
            },
        },
    ]
    sources = [
        {
            "index": 11,
            "name": "alsa_output.pci-0000_04_00.6.analog-stereo.monitor",
            "description": "Monitor of Audio Interno",
            "properties": {"device.class": "monitor"},
        },
        {
            "index": 12,
            "name": "easyeffects_source",
            "description": "Easy Effects Source",
            "properties": {"node.virtual": "true"},
        },
        {
            "index": 13,
            "name": "alsa_input.pci-0000_04_00.6.analog-stereo",
            "description": "Micrófono interno",
            "state": "SUSPENDED",
            "mute": False,
            "volume": {"front-left": {"value": 32768, "value_percent": "50%"}},
            "properties": {"device.name": "alsa_card.pci-0000_04_00.6", "device.bus": "pci"},
            "ports": [{"name": "analog-input-internal-mic", "description": "Micrófono interno", "availability": "unknown"}],
            "active_port": "analog-input-internal-mic",
        },
    ]
    cards = [
        {
            "index": 1,
            "name": "bluez_card.AA_BB_CC_DD_EE_FF",
            "active_profile": "a2dp-sink-aac",
            "properties": {"device.bus": "bluetooth", "api.bluez5.address": "AA:BB:CC:DD:EE:FF"},
            "profiles": {
                "off": {"description": "Apagado", "available": True, "priority": 0},
                "a2dp-sink": {"description": "High Fidelity Playback (A2DP Sink, codec LDAC)", "available": True, "priority": 133},
                "a2dp-sink-aac": {"description": "High Fidelity Playback (A2DP Sink, codec AAC)", "available": True, "priority": 132},
                "headset-head-unit": {"description": "Headset Head Unit (HSP/HFP, codec CVSD)", "available": True, "priority": 6},
            },
        }
    ]
    sink_inputs = [
        {
            "index": 100,
            "sink": 20,
            "mute": False,
            "corked": False,
            "volume": {"front-left": {"value": 65536, "value_percent": "100%"}},
            "properties": {"application.name": "Opera", "media.name": "Playback"},
        },
        {
            "index": 101,
            "sink": 10,
            "mute": False,
            "corked": False,
            "volume": {"front-left": {"value": 65536, "value_percent": "100%"}},
            "properties": {"application.name": "ee_soe_output_level", "application.id": "com.github.wwmm.easyeffects"},
        },
    ]
    source_outputs = [
        {
            "index": 200,
            "source": 13,
            "mute": False,
            "corked": False,
            "volume": {"mono": {"value": 65536, "value_percent": "100%"}},
            "properties": {"application.name": "orion-audio-meter"},
        },
        {
            "index": 201,
            "source": 13,
            "mute": False,
            "corked": False,
            "volume": {"mono": {"value": 65536, "value_percent": "100%"}},
            "properties": {"application.name": "Discord"},
        },
    ]
    pw_links = "\n".join([
        "ee_soe_output_level:output_FL",
        "  |-> alsa_output.pci-0000_04_00.6.analog-stereo:playback_FL",
        "ee_soe_output_level:output_FR",
        "  |-> alsa_output.pci-0000_04_00.6.analog-stereo:playback_FR",
    ])
    info = {
        "server_name": "PulseAudio (on PipeWire)",
        "default_sink_name": "bluez_output.AA_BB_CC_DD_EE_FF.1",
        "default_source_name": "alsa_input.pci-0000_04_00.6.analog-stereo",
    }
    return info, sinks, sources, sink_inputs, source_outputs, cards, pw_links


class AudioEstudioTest(unittest.TestCase):
    def test_filtrado_virtual_e_internos_y_bt_dinamico(self):
        info, sinks, sources, sink_inputs, source_outputs, cards, pw_links = _sample_fixtures()
        st = ae.build_state(
            info=info,
            sinks=sinks,
            sources=sources,
            sink_inputs=sink_inputs,
            source_outputs=source_outputs,
            cards=cards,
            pw_links_raw=pw_links,
            baterias={"AA:BB:CC:DD:EE:FF": 82},
            ee_bypass_override=False,
            ee_running_override=True,
        )
        sink_names = [s["name"] for s in st["salidas"]]
        self.assertNotIn("easyeffects_sink", sink_names)
        self.assertEqual(len(st["salidas"]), 2)
        src_names = [s["name"] for s in st["entradas"]]
        self.assertEqual(src_names, ["alsa_input.pci-0000_04_00.6.analog-stereo"])
        self.assertEqual([a["name"] for a in st["apps_salida"]], ["Opera"])
        self.assertEqual([a["name"] for a in st["apps_entrada"]], ["Discord"])

        bt = next(s for s in st["salidas"] if s["kind"] == "bluetooth")
        self.assertTrue(bt["is_default"])
        self.assertEqual(bt["bluetooth"]["battery"], 82)
        self.assertEqual(bt["bluetooth"]["codec"], "AAC")
        self.assertNotIn("off", [p["name"] for p in bt["bluetooth"]["profiles"]])
        self.assertTrue(st["easyeffects"]["misrouted"])
        self.assertGreaterEqual(st["desalineadas"], 1)

    def test_volumen_y_balance(self):
        self.assertEqual(ae.calcular_canales_volumen(100, 0.0), (100, 100))
        self.assertEqual(ae.calcular_canales_volumen(100, -1.0), (100, 0))
        self.assertEqual(ae.calcular_canales_volumen(100, 1.0), (0, 100))
        self.assertEqual(ae.calcular_canales_volumen(150, 0.5), (75, 150))
        self.assertEqual(ae.calcular_canales_volumen(220, 0.0), (150, 150))
        self.assertEqual(ae.calcular_canales_volumen(-10, 0.0), (0, 0))

    def test_sync_routes_realigns_easyeffects_y_apps(self):
        info, sinks, _, sink_inputs, _, _, pw_links = _sample_fixtures()
        sink_inputs = [
            {
                "index": 100,
                "sink": 10,  # atascada en bocinas internas
                "properties": {"application.name": "Opera"},
            }
        ]
        llamadas = []

        def fake_pactl_json(*args, fallback=None):
            if args == ("info",):
                return info
            if args == ("list", "sinks"):
                return sinks
            if args == ("list", "sink-inputs"):
                return sink_inputs
            return fallback

        def fake_run(cmd, timeout=4.0):
            llamadas.append(cmd)
            if cmd[:2] == ["pw-link", "-l"]:
                return 0, pw_links, ""
            return 0, "", ""

        with patch.object(ae, "_pactl_json", side_effect=fake_pactl_json), \
             patch.object(ae, "_run", side_effect=fake_run):
            res = ae.cmd_sync_routes()

        self.assertTrue(res["ok"])
        self.assertGreaterEqual(res["reparados"], 1)
        self.assertTrue(any(c[:3] == ["pw-link", "-d", "ee_soe_output_level:output_FL"] for c in llamadas))
        self.assertTrue(any(c == ["pw-link", "ee_soe_output_level:output_FL", "bluez_output.AA_BB_CC_DD_EE_FF.1:playback_FL"] for c in llamadas))
        self.assertTrue(any(c == ["pactl", "move-sink-input", "100", "bluez_output.AA_BB_CC_DD_EE_FF.1"] for c in llamadas))

    def test_set_default_sink_rechaza_virtual_y_realinea(self):
        _, sinks, _, _, _, _, pw_links = _sample_fixtures()
        with patch.object(ae, "_pactl_json", return_value=sinks):
            res_virt = ae.cmd_set_default_sink("easyeffects_sink")
        self.assertFalse(res_virt["ok"])

        llamadas = []

        def fake_pactl_json(*args, fallback=None):
            if args == ("list", "sinks"):
                return sinks
            if args == ("list", "sink-inputs"):
                return []
            return fallback

        def fake_run(cmd, timeout=4.0):
            llamadas.append(cmd)
            if cmd[:2] == ["pw-link", "-l"]:
                return 0, pw_links, ""
            return 0, "", ""

        with patch.object(ae, "_pactl_json", side_effect=fake_pactl_json), \
             patch.object(ae, "_run", side_effect=fake_run), \
             patch.object(ae.time, "sleep"):
            res = ae.cmd_set_default_sink("bluez_output.AA_BB_CC_DD_EE_FF.1")

        self.assertTrue(res["ok"])
        self.assertIn(["pactl", "set-default-sink", "bluez_output.AA_BB_CC_DD_EE_FF.1"], llamadas)
        self.assertTrue(any(c[:2] == ["pw-link", "ee_soe_output_level:output_FL"] for c in llamadas))

    def test_generar_wav_prueba_canales(self):
        for canal in ("left", "right", "both"):
            data = ae.generar_wav_prueba(canal, sample_rate=48000, duracion=0.1)
            self.assertEqual(data[:4], b"RIFF")
            with wave.open(io.BytesIO(data), "rb") as wf:
                self.assertEqual(wf.getnchannels(), 2)
                self.assertEqual(wf.getsampwidth(), 2)
                self.assertEqual(wf.getframerate(), 48000)
                raw = wf.readframes(wf.getnframes())
            samples = struct.unpack(f"<{len(raw) // 2}h", raw)
            left_max = max(abs(x) for x in samples[0::2])
            right_max = max(abs(x) for x in samples[1::2])
            if canal == "left":
                self.assertGreater(left_max, 500)
                self.assertEqual(right_max, 0)
            elif canal == "right":
                self.assertEqual(left_max, 0)
                self.assertGreater(right_max, 500)
            else:
                self.assertGreater(left_max, 500)
                self.assertGreater(right_max, 500)

    def test_estado_en_vivo_pipewire(self):
        r = subprocess.run(["python3", str(SCRIPT), "estado"], capture_output=True, text=True, timeout=8)
        self.assertEqual(r.returncode, 0, r.stderr)
        st = json.loads(r.stdout)
        for key in ("salidas", "entradas", "apps_salida", "apps_entrada", "easyeffects", "rutas", "desalineadas"):
            self.assertIn(key, st)
        for s in st["salidas"]:
            self.assertNotEqual(s["name"], "easyeffects_sink")
        for e in st["entradas"]:
            self.assertFalse(e["name"].endswith(".monitor"))
            self.assertNotEqual(e["name"], "easyeffects_source")

    def test_move_app_fuera_y_vuelta_easyeffects(self):
        import tempfile
        info, sinks, _, sink_inputs, _, _, pw_links = _sample_fixtures()
        sink_inputs[0]["properties"]["node.name"] = "Opera"
        sink_inputs[0]["properties"]["object.id"] = 135
        llamadas = []

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            presets = tmp_path / "output"
            presets.mkdir()
            base_file = presets / "Portatil.json"
            base_content = {"output": {"blocklist": ["buds_pceq."], "plugins_order": []}}
            base_file.write_text(json.dumps(base_content), encoding="utf-8")
            rutas_file = tmp_path / "rutas.json"
            estado_sonido = tmp_path / "sonido"
            estado_sonido.write_text("Portatil", encoding="utf-8")

            def fake_pactl_json(*args, fallback=None):
                if args == ("info",):
                    return info
                if args == ("list", "sinks"):
                    return sinks
                if args == ("list", "sink-inputs"):
                    return sink_inputs
                return fallback

            def fake_run(cmd, timeout=4.0):
                llamadas.append(cmd)
                if cmd[:2] == ["pw-link", "-l"]:
                    return 0, pw_links, ""
                return 0, "", ""

            with patch.object(ae, "PRESETS_DIR", presets), \
                 patch.object(ae, "RUTAS_STATE", rutas_file), \
                 patch.object(ae, "ESTADO_SONIDO", estado_sonido), \
                 patch.object(ae, "_pactl_json", side_effect=fake_pactl_json), \
                 patch.object(ae, "_run", side_effect=fake_run), \
                 patch.object(ae, "_sink_actual_de_stream", return_value="bluez_output.AA_BB_CC_DD_EE_FF.1"), \
                 patch.object(ae.time, "sleep"):
                res_out = ae.cmd_move_app("out", "100", "bluez_output.AA_BB_CC_DD_EE_FF.1")

            self.assertTrue(res_out["ok"], res_out)
            # No modifica el preset base
            self.assertEqual(json.loads(base_file.read_text(encoding="utf-8"))["output"]["blocklist"], ["buds_pceq."])
            # Genera _orion_rutas.json con la exclusión
            rt_data = json.loads((presets / "_orion_rutas.json").read_text(encoding="utf-8"))
            self.assertIn("Opera", rt_data["output"]["blocklist"])
            self.assertIn("buds_pceq.", rt_data["output"]["blocklist"])
            self.assertIn(["easyeffects", "-l", "_orion_rutas"], llamadas)
            self.assertIn(["pw-metadata", "-n", "default", "-d", "135", "target.node"], llamadas)
            self.assertIn(["pactl", "move-sink-input", "100", "bluez_output.AA_BB_CC_DD_EE_FF.1"], llamadas)
            self.assertNotIn("_orion_rutas", ae._listar_presets_ee())

            # Verificar que en build_state la ruta fija NO se marca como desalineada
            sink_inputs_bt = [dict(sink_inputs[0], sink=30)]
            st_fija = ae.build_state(
                info={"default_sink_name": "alsa_output.pci-0000_04_00.6.analog-stereo", "default_source_name": ""},
                sinks=sinks,
                sources=[],
                sink_inputs=sink_inputs_bt,
                source_outputs=[],
                cards=[],
                pw_links_raw=pw_links,
                baterias={},
                ee_bypass_override=False,
                ee_running_override=True,
                rutas_state_override=json.loads(rutas_file.read_text(encoding="utf-8")),
            )
            self.assertEqual(st_fija["desalineadas"], 0)
            self.assertTrue(st_fija["apps_salida"][0]["fijada"])
            self.assertTrue(any(r["detalle"] == "Ruta fija" for r in st_fija["rutas"]))

            # Mover de vuelta a la salida de EasyEffects restaura preset base y elimina _orion_rutas.json
            llamadas.clear()
            with patch.object(ae, "PRESETS_DIR", presets), \
                 patch.object(ae, "RUTAS_STATE", rutas_file), \
                 patch.object(ae, "ESTADO_SONIDO", estado_sonido), \
                 patch.object(ae, "_pactl_json", side_effect=fake_pactl_json), \
                 patch.object(ae, "_run", side_effect=fake_run), \
                 patch.object(ae.time, "sleep"):
                res_back = ae.cmd_move_app("out", "100", "alsa_output.pci-0000_04_00.6.analog-stereo")

            self.assertTrue(res_back["ok"], res_back)
            self.assertFalse((presets / "_orion_rutas.json").exists())
            self.assertIn(["easyeffects", "-l", "Portatil"], llamadas)
            self.assertIn(["pactl", "move-sink-input", "100", "easyeffects_sink"], llamadas)

    def test_move_all_apps_limpia_rutas_fijas(self):
        import tempfile
        info, sinks, _, sink_inputs, _, _, pw_links = _sample_fixtures()
        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            presets = tmp_path / "output"
            presets.mkdir()
            (presets / "Portatil.json").write_text(json.dumps({"output": {"blocklist": ["buds_pceq."]}}), encoding="utf-8")
            (presets / "_orion_rutas.json").write_text("{}", encoding="utf-8")
            rutas_file = tmp_path / "rutas.json"
            rutas_file.write_text(json.dumps({"excluidas_ee": ["Opera"], "rutas_app": {"Opera": "bluez_output.AA_BB_CC_DD_EE_FF.1"}}), encoding="utf-8")
            estado_sonido = tmp_path / "sonido"
            estado_sonido.write_text("Portatil", encoding="utf-8")

            def fake_pactl_json(*args, fallback=None):
                if args == ("info",):
                    return info
                if args == ("list", "sinks"):
                    return sinks
                if args == ("list", "sink-inputs"):
                    return sink_inputs
                return fallback

            with patch.object(ae, "PRESETS_DIR", presets), \
                 patch.object(ae, "RUTAS_STATE", rutas_file), \
                 patch.object(ae, "ESTADO_SONIDO", estado_sonido), \
                 patch.object(ae, "_pactl_json", side_effect=fake_pactl_json), \
                 patch.object(ae, "_run", return_value=(0, pw_links, "")):
                res = ae.cmd_move_all_apps("alsa_output.pci-0000_04_00.6.analog-stereo")

            self.assertTrue(res["ok"])
            self.assertEqual(json.loads(rutas_file.read_text(encoding="utf-8")), {"excluidas_ee": [], "rutas_app": {}})
            self.assertFalse((presets / "_orion_rutas.json").exists())


if __name__ == "__main__":
    unittest.main()
