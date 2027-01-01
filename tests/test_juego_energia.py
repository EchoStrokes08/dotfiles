"""Activación compartida de GameMode y escritorio, con servicios simulados."""
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

RAIZ = Path(__file__).resolve().parents[1]
ENERGIA = RAIZ / "hypr/.config/hypr/scripts/juego-energia.sh"
FSR = RAIZ / "hypr/.config/hypr/scripts/juego-fsr.sh"


class Energia(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(prefix="juego-energia-")
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.bin = self.base / "bin"
        self.bin.mkdir()
        self.runtime = self.base / "runtime"
        self.runtime.mkdir()
        self.perfil = self.base / "perfil"
        self.perfil.write_text("balanced\n")
        self.potencia_estado = self.base / "juego-potencia.estado"
        self.power_supply = self.base / "power_supply"
        self.power_supply.mkdir()
        self.env = {**os.environ, "PATH": str(self.bin) + ":" + os.environ["PATH"],
                    "XDG_RUNTIME_DIR": str(self.runtime), "PERFIL_PRUEBA": str(self.perfil),
                    "JUEGO_POTENCIA_ESTADO": str(self.potencia_estado),
                    "POWER_SUPPLY_DIR": str(self.power_supply),
                    "ORION_JUEGO_SIN_PERFIL": "1"}
        self.mock("powerprofilesctl", '''case "$1" in
get) cat "$PERFIL_PRUEBA" ;;
set) [ "${FALLAR_PERFIL:-0}" = 1 ] && exit 1; printf '%s\\n' "$2" > "$PERFIL_PRUEBA" ;;
esac''')
        self.mock("id", 'if [ "$1" = -nG ]; then echo oscar; else echo 1000; fi')
        self.mock("systemctl", "exit 0")
        self.mock("pgrep", "exit 1")
        self.mock("playerctl", "exit 1")
        self.mock("systemd-inhibit", 'trap "exit 0" TERM INT; while :; do sleep 0.2; done')

    def mock(self, nombre, cuerpo):
        ruta = self.bin / nombre
        ruta.write_text("#!/usr/bin/env bash\n" + cuerpo + "\n")
        ruta.chmod(0o755)

    def energia(self, *args):
        return subprocess.run(["bash", str(ENERGIA), *args], env=self.env,
                              capture_output=True, text=True, timeout=5)

    def test_ambos_origenes_conservan_potencia_hasta_que_sale_el_ultimo(self):
        for origen in ("gamemode", "escritorio"):
            self.assertEqual(self.energia("inicio", origen).returncode, 0)
        self.assertEqual(self.perfil.read_text().strip(), "performance")
        self.assertEqual((self.runtime / "juego-energia.perfil").read_text().strip(), "balanced")
        self.energia("fin", "gamemode")
        self.assertTrue((self.runtime / "juego-activo").exists())
        self.assertEqual(self.perfil.read_text().strip(), "performance")
        self.energia("fin", "escritorio")
        self.assertFalse((self.runtime / "juego-activo").exists())
        self.assertEqual(self.perfil.read_text().strip(), "balanced")

    def test_inicio_repetido_no_pierde_perfil_y_fin_sin_juego_no_lo_cambia(self):
        self.energia("fin", "escritorio")
        self.assertEqual(self.perfil.read_text().strip(), "balanced")
        self.energia("inicio")
        self.energia("inicio")
        self.assertEqual((self.runtime / "juego-energia.perfil").read_text().strip(), "balanced")

    def test_perfil_fallido_se_informa(self):
        self.env["FALLAR_PERFIL"] = "1"
        r = self.energia("inicio")
        self.assertIn("No se pudo activar", r.stderr)
        self.assertEqual(self.perfil.read_text().strip(), "balanced")

    def test_origen_desconocido_no_activa_juego(self):
        self.assertEqual(self.energia("inicio", "otro").returncode, 2)
        self.assertFalse((self.runtime / "juego-activo").exists())

    def whatsapp(self, respuesta, espera="0"):
        """Simula WhatsApp abierto y un aviso que responde `respuesta`; devuelve el registro de systemctl."""
        registro = self.base / "systemctl.log"
        self.env.update(REGISTRO=str(registro), RESPUESTA=respuesta, ESPERA=espera)
        self.mock("systemctl", '''if [ "$2" = list-units ]; then
    case "$*" in *zapzap*) echo "app-flatpak-com.rtosta.zapzap-1.scope loaded active running x" ;; esac
elif [ "$2" = is-active ]; then exit 3
else echo "$*" >> "$REGISTRO"; fi''')
        self.mock("notify-send", 'echo 42; sleep "$ESPERA"; [ -n "$RESPUESTA" ] && echo "$RESPUESTA"; exit 0')
        self.mock("gdbus", 'echo "gdbus $*" >> "$REGISTRO"')
        return registro

    def esperar_pregunta(self):
        import time
        for _ in range(100):
            if not (self.runtime / "juego-pregunta").exists():
                return
            pid = (self.runtime / "juego-pregunta").read_text().strip()
            if not Path(f"/proc/{pid}").exists():
                return
            time.sleep(0.05)
        self.fail("la pregunta de WhatsApp no terminó")

    def test_whatsapp_no_se_toca_sin_preguntar(self):
        registro = self.whatsapp("")
        self.assertEqual(self.energia("inicio").returncode, 0)
        self.esperar_pregunta()
        self.assertNotIn("zapzap", registro.read_text() if registro.exists() else "")
        self.assertFalse((self.runtime / "juego-congeladas").exists())

    def test_whatsapp_pausado_si_se_elige_y_vuelve_al_terminar(self):
        registro = self.whatsapp("pausar")
        self.energia("inicio")
        self.esperar_pregunta()
        self.assertIn("--user freeze app-flatpak-com.rtosta.zapzap-1.scope", registro.read_text())
        self.energia("fin")
        self.assertIn("--user thaw app-flatpak-com.rtosta.zapzap-1.scope", registro.read_text())

    def test_whatsapp_cerrado_si_se_elige(self):
        registro = self.whatsapp("cerrar")
        self.energia("inicio")
        self.esperar_pregunta()
        self.assertIn("--user stop app-flatpak-com.rtosta.zapzap-1.scope", registro.read_text())

    def test_fin_del_juego_cancela_la_pregunta_y_cierra_el_aviso(self):
        import time
        registro = self.whatsapp("pausar", espera="30")
        self.energia("inicio")
        # Esperar a que notify-send publique el ID antes de cerrar el juego (evita carrera en CPU cargada)
        for _ in range(60):
            if any(p.read_text().strip().startswith("42") for p in self.runtime.glob("juego-pregunta.*")):
                break
            time.sleep(0.05)
        self.energia("fin")
        self.esperar_pregunta()
        for _ in range(40):
            if registro.exists() and "CloseNotification 42" in registro.read_text():
                break
            time.sleep(0.05)
        texto = registro.read_text() if registro.exists() else ""
        self.assertNotIn("freeze", texto)
        self.assertIn("CloseNotification 42", texto)

    def test_lanzador_nativo_preserva_argumentos_y_codigo_de_salida(self):
        self.mock("gamemoderun", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"; exit 7')
        r = subprocess.run(["bash", str(FSR), "juego", "ruta con espacios", "--opcion"],
                           env={**self.env, "FSR_RES": "native"}, capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 7)
        self.assertEqual(self.perfil.read_text().splitlines(), ["juego", "ruta con espacios", "--opcion"])

    def test_resolucion_invalida_no_ejecuta_el_juego(self):
        r = subprocess.run(["bash", str(FSR), "juego"], env={**self.env, "FSR_RES": "720p"},
                           capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 2)

    def test_fsr_reescala_sin_limitar_fps_y_preserva_argumentos(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"; exit 7')
        self.mock("hyprctl", '''echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": false}]' ''')
        r = subprocess.run(["bash", str(FSR), "juego", "ruta con espacios"],
                           env={**self.env, "FSR_RES": "1280x720", "FSR_FPS": "0", "FSR_RT": "0"}, capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 7)
        self.assertEqual(self.perfil.read_text().splitlines(),
                         ["-w", "1280", "-h", "720", "-W", "1920", "-H", "1080",
                          "--immediate-flips", "-F", "fsr", "-f", "--", "gamemoderun", "juego", "ruta con espacios"])

    def test_fsr_monitor_ilegible_usa_salida_conocida_y_limite_opcional(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"')
        self.mock("hyprctl", "exit 1")
        r = subprocess.run(["bash", str(FSR), "juego"],
                           env={**self.env, "FSR_RES": "960x540", "FSR_FPS": "60", "FSR_TEARING": "0", "FSR_RT": "0"}, capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        args = self.perfil.read_text().splitlines()
        self.assertEqual(args[:10], ["-w", "960", "-h", "540", "-W", "1920", "-H", "1080", "-r", "60"])
        self.assertNotIn("--immediate-flips", args)

    def test_fsr_sharpness_rt_vrr_y_variables_mesa(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"; printf "%s|%s|%s|%s\\n" "$AMD_VULKAN_ICD" "$MESA_SHADER_CACHE_MAX_SIZE" "$mesa_glthread" "$WINEDEBUG" > "$PERFIL_PRUEBA.env"')
        self.mock("hyprctl", '''echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": true}]' ''')
        r = subprocess.run(["bash", str(FSR), "juego"],
                           env={**self.env, "FSR_RES": "1280x720", "FSR_SHARPNESS": "5", "FSR_RT": "1", "FSR_VRR": "auto"},
                           capture_output=True, text=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        args = self.perfil.read_text().splitlines()
        for flag in ("--sharpness", "5", "--immediate-flips", "--rt", "--adaptive-sync"):
            self.assertIn(flag, args)
        self.assertEqual((self.base / "perfil.env").read_text().strip(), "RADV|12G|true|-all")

    def test_fsr_vrr_auto_detecta_vrr_capable_con_misc_vrr(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"')
        self.mock("hyprctl", '''if [ "$1" = monitors ]; then
    echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": false, "hardwareDetails": {"vrrCapable": true}}]'
elif [ "$1" = getoption ] && [ "$2" = misc:vrr ]; then
    echo 'int: 2'
fi''')
        r = subprocess.run(["bash", str(FSR), "juego"],
                           env={**self.env, "FSR_RES": "1280x720", "FSR_RT": "0", "FSR_VRR": "auto"},
                           capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        self.assertIn("--adaptive-sync", self.perfil.read_text().splitlines())

    def test_fsr_overlay_desactivado_y_hud_activo(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"; printf "%s" "${LD_PRELOAD-UNSET}" > "$PERFIL_PRUEBA.env"')
        self.mock("mangoapp", "exit 0")
        self.mock("mangohud", 'printf "MANGOHUD|%s\\n" "$*" > "$PERFIL_PRUEBA"')
        self.mock("gamemoderun", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA.gm"; exec "$@"')
        self.mock("hyprctl", '''echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": false}]' ''')
        r = subprocess.run(["bash", str(FSR), "juego"],
                           env={**self.env, "FSR_RES": "1280x720", "FSR_RT": "0",
                                "FSR_OVERLAY": "0", "FSR_HUD": "1",
                                "LD_PRELOAD": "/ruta/gameoverlayrenderer.so"},
                           capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        args = self.perfil.read_text().splitlines()
        self.assertIn("--mangoapp", args)
        self.assertNotIn("LD_PRELOAD=/ruta/gameoverlayrenderer.so", args)
        self.assertEqual((self.base / "perfil.env").read_text(), "UNSET")

        rn = subprocess.run(["bash", str(FSR), "juego_nativo"],
                            env={**self.env, "FSR_RES": "native", "FSR_OVERLAY": "0", "FSR_HUD": "1",
                                 "LD_PRELOAD": "/ruta/gameoverlayrenderer.so"},
                            capture_output=True, timeout=5)
        self.assertEqual(rn.returncode, 0)
        self.assertEqual(self.perfil.read_text().strip(), "MANGOHUD|juego_nativo")

    def test_fsr_rt_auto_detecta_cap_sys_nice(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"')
        self.mock("hyprctl", '''echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": false}]' ''')
        self.mock("getcap", 'echo "$1 cap_sys_nice=eip"')
        r = subprocess.run(["bash", str(FSR), "juego"],
                           env={**self.env, "FSR_RES": "1280x720", "FSR_RT": "auto", "FSR_VRR": "0"},
                           capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        args = self.perfil.read_text().splitlines()
        self.assertIn("--rt", args)
        self.assertNotIn("--adaptive-sync", args)

    def test_fsr_preserva_ld_preload_tras_gamescope(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"; printf "%s" "${LD_PRELOAD-UNSET}" > "$PERFIL_PRUEBA.env"')
        self.mock("hyprctl", '''echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": false}]' ''')
        r = subprocess.run(["bash", str(FSR), "juego"],
                           env={**self.env, "FSR_RES": "1280x720", "FSR_RT": "0",
                                "LD_PRELOAD": "/ruta/gameoverlayrenderer.so"},
                           capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        args = self.perfil.read_text().splitlines()
        self.assertEqual(args[-5:], ["--", "env", "LD_PRELOAD=/ruta/gameoverlayrenderer.so", "gamemoderun", "juego"])
        self.assertEqual((self.base / "perfil.env").read_text(), "UNSET")

    def test_fsr_nativo_en_gamescope_omite_filtro_fsr(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"')
        self.mock("hyprctl", '''echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": false}]' ''')
        r = subprocess.run(["bash", str(FSR), "juego"],
                           env={**self.env, "FSR_RES": "1920x1080", "FSR_FPS": "0", "FSR_RT": "0"},
                           capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        args = self.perfil.read_text().splitlines()
        self.assertEqual(args, ["-w", "1920", "-h", "1080", "-W", "1920", "-H", "1080",
                                "--immediate-flips", "-f", "--", "gamemoderun", "juego"])
        self.assertNotIn("-F", args)
        self.assertNotIn("fsr", args)

    def test_perfil_por_juego_sobrescribe_fsr_res_native(self):
        self.mock("gamescope", 'printf "%s\\n" "$@" > "$PERFIL_PRUEBA"')
        self.mock("hyprctl", '''echo '[{"focused": true, "width": 1920, "height": 1080, "vrr": false}]' ''')
        cfg_home = self.base / "xdg_cfg"
        juegos_dir = cfg_home / "orion" / "juegos"
        juegos_dir.mkdir(parents=True)
        (juegos_dir / "322170.env").write_text("# Perfil\nFSR_RES=1920x1080\n")
        env = {k: v for k, v in self.env.items() if k != "ORION_JUEGO_SIN_PERFIL"}
        env.update({"XDG_CONFIG_HOME": str(cfg_home), "SteamAppId": "322170", "FSR_RES": "native", "FSR_RT": "0"})
        r = subprocess.run(["bash", str(FSR), "juego"], env=env, capture_output=True, timeout=5)
        self.assertEqual(r.returncode, 0)
        args = self.perfil.read_text().splitlines()
        self.assertEqual(args[:8], ["-w", "1920", "-h", "1080", "-W", "1920", "-H", "1080"])
        self.assertNotIn("-F", args)
        self.assertNotIn("fsr", args)

    def test_fsr_rechaza_opciones_invalidas(self):
        for extra in ({"FSR_TEARING": "2"}, {"FSR_SHARPNESS": "21"}, {"FSR_SHARPNESS": "abc"},
                      {"FSR_RT": "si"}, {"FSR_VRR": "talvez"}, {"FSR_OVERLAY": "2"}, {"FSR_HUD": "si"}):
            r = subprocess.run(["bash", str(FSR), "juego"], env={**self.env, **extra},
                               capture_output=True, timeout=5)
            self.assertEqual(r.returncode, 2, extra)

    def test_syncthing_se_congela_y_descongela(self):
        registro = self.base / "systemctl.log"
        self.env["REGISTRO"] = str(registro)
        self.mock("systemctl", '''if [ "$2" = is-active ]; then exit 0; fi
echo "$*" >> "$REGISTRO"''')
        self.assertEqual(self.energia("inicio").returncode, 0)
        self.assertIn("--user freeze syncthing.service", registro.read_text())
        self.assertEqual(self.energia("fin").returncode, 0)
        self.assertIn("--user thaw syncthing.service", registro.read_text())

    def test_inhibidor_se_inicia_y_se_detiene(self):
        import time
        self.mock("systemd-inhibit", 'trap "exit 0" TERM INT; while :; do sleep 0.2; done')
        self.assertEqual(self.energia("inicio").returncode, 0)
        pid_file = self.runtime / "juego-inhibidor.pid"
        self.assertTrue(pid_file.exists())
        pid = int(pid_file.read_text().strip())
        self.assertTrue(Path(f"/proc/{pid}").exists())
        self.assertEqual(self.energia("fin").returncode, 0)
        self.assertFalse(pid_file.exists())
        for _ in range(20):
            if not Path(f"/proc/{pid}").exists():
                break
            time.sleep(0.05)
        self.assertFalse(Path(f"/proc/{pid}").exists())

    def test_potencia_gestiona_gpu_evita_gpuclockctl(self):
        registro = self.base / "pkexec.log"
        self.env["REGISTRO"] = str(registro)
        self.potencia_estado.write_text("accion=subir\ngpu_gestionada=1\n")
        self.mock("id", 'if [ "$1" = -nG ]; then echo "orion gamemode"; else echo 1000; fi')
        self.mock("pkexec", 'echo "$*" >> "$REGISTRO"')
        self.assertEqual(self.energia("inicio").returncode, 0)
        self.assertEqual(self.energia("fin").returncode, 0)
        self.assertFalse(registro.exists(), "no debe llamar a pkexec si juego-potencia gestiona GPU")

    def test_diagnostico_completo_y_resumen(self):
        self.potencia_estado.write_text("accion=fabrica\ntemperatura=42\ncorte_por_calor=0\nryzenadj=activo\ngpu_gestionada=1\n")
        r = self.energia("diagnostico")
        self.assertEqual(r.returncode, 0)
        self.assertIn("DIAGNÓSTICO DE RENDIMIENTO EN JUEGOS", r.stdout)
        self.assertIn("juego-potencia:", r.stdout)
        self.assertIn("42°C", r.stdout)
        resumen = self.energia("diagnostico", "--resumen")
        self.assertEqual(resumen.returncode, 0)
        self.assertEqual(len(resumen.stdout.strip().splitlines()), 1)
        self.assertIn("perfil=balanced", resumen.stdout)

    def test_quickshell_aviso_juego_y_sin_errores_stderr(self):
        import time
        (self.runtime / "quickshell").mkdir()
        qs_log = self.base / "qs.log"
        self.env["QS_LOG"] = str(qs_log)
        self.mock("qs", 'echo "$*" >> "$QS_LOG"')
        r_ini = self.energia("inicio", "escritorio")
        self.assertEqual(r_ini.returncode, 0)
        self.assertEqual(r_ini.stderr, "")
        for _ in range(40):
            if qs_log.exists() and "avisoJuego mostrar" in qs_log.read_text():
                break
            time.sleep(0.05)
        self.assertIn("ipc call avisoJuego mostrar", qs_log.read_text())
        r_fin = self.energia("fin", "escritorio")
        self.assertEqual(r_fin.returncode, 0)
        self.assertEqual(r_fin.stderr, "")
        for _ in range(40):
            if "avisoJuego ocultar" in qs_log.read_text():
                break
            time.sleep(0.05)
        self.assertIn("ipc call avisoJuego ocultar", qs_log.read_text())


if __name__ == "__main__":
    unittest.main()
