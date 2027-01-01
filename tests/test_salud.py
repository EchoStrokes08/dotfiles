"""Salud, actualizaciones seguras, reabrir ventana y fin de jornada (sin tocar el sistema real)."""
import datetime as dt
from contextlib import redirect_stdout
import io
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import call, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "hypr/.config/hypr/scripts"))
import actualizar  # noqa: E402
import brujula as b  # noqa: E402
import respaldo_brujula as respaldo  # noqa: E402
import salud  # noqa: E402


class Salud(unittest.TestCase):
    def test_orden_y_fallo_aislado(self):
        def roto():
            raise RuntimeError("x")
        fijas = [lambda: salud.c("a", "A", "ok", "", ""), lambda: salud.c("b", "B", "mal", "", ""), roto,
                 lambda: salud.c("d", "D", "aviso", "", "")]
        with patch.object(salud, "COMPROBACIONES", fijas):
            d = salud.todo()
        self.assertEqual([x["estado"] for x in d["comprobaciones"]], ["mal", "aviso", "info", "ok"])
        self.assertEqual(d["estado"], "mal")
        self.assertEqual(salud.resumen(d), "2 cosas que revisar: b, d")

    def test_umbrales(self):
        with patch.object(salud.shutil, "disk_usage", lambda p: (100 * 2**30, 96 * 2**30, 4 * 2**30)), \
                patch.object(salud, "fs_raiz", lambda: "ext4"):
            r = salud.espacio()
            self.assertEqual(r["estado"], "mal")
            self.assertIn("ext4", r["detalle"])
        with patch.object(salud, "sh", lambda a, timeout=6: "\n".join(["usb 1-1: device descriptor read/64, error -71"] * 3)):
            self.assertEqual(salud.usb()["valor"], "3 errores")
        self.assertEqual(salud.hace(86400 + 5), "hace 1 día")

    def test_btrfs_omitido_en_ext4(self):
        with patch.object(salud, "fs_raiz", lambda: "ext4"):
            self.assertIsNone(salud.scrub())
            self.assertIsNone(salud.snapshots())
            with patch.object(salud, "COMPROBACIONES", [salud.scrub, salud.snapshots, lambda: salud.c("ok", "OK", "ok", "", "")]):
                d = salud.todo()
            self.assertEqual([x["id"] for x in d["comprobaciones"]], ["ok"])

    def test_arranque_graficos_caidas_y_potencia(self):
        with patch.object(salud, "sh", lambda a, timeout=5: "Startup finished in 3.0s (kernel) + 6.816s (userspace) = 18.764s"):
            r = salud.arranque()
            self.assertEqual(r["estado"], "aviso")
            self.assertIn("18.8 s", r["valor"])
        with patch.object(salud.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, stdout="\n".join([
            "Wed 2026-12-30 12:00:00 -05 1 1000 1000 SIGSEGV present /usr/lib/hyprpolkitagent/hyprpolkitagent 2M"
        ] * 4))):
            r = salud.caidas()
            self.assertEqual(r["estado"], "aviso")
            self.assertIn("hyprpolkitagent", r["detalle"])
        with tempfile.TemporaryDirectory() as t:
            est = Path(t) / "juego-potencia.estado"
            est.write_text("ryzenadj=no_disponible\nperfil_plataforma=balanced\nepp=balance_performance\n")
            orig_path = salud.Path
            def fake_path(p):
                return est if p == "/run/juego-potencia.estado" else orig_path(p)
            with patch.object(salud, "Path", fake_path):
                r = salud.potencia_kernel()
            self.assertEqual(r["estado"], "aviso")
            self.assertIn("ryzenadj no disponible", r["detalle"])

            est.write_text("ryzenadj=no_disponible\ngpu_gestionada=1\nperfil_plataforma=balanced\nepp=balance_performance\n")
            fake_uname = type("U", (), {"release": "7.3.11-arch1-2"})()
            with patch.object(salud, "Path", fake_path), patch.object(salud.os, "uname", return_value=fake_uname):
                r2 = salud.potencia_kernel()
            self.assertEqual(r2["estado"], "ok")
            self.assertIn("GPU DPM", r2["detalle"])

    def test_arranque_con_firmware_y_bateria_kernel_73(self):
        with patch.object(salud, "sh", lambda a, timeout=5: "Startup finished in 20.5s (firmware) + 3.4s (loader) + 0.7s (kernel) + 5.5s (initrd) + 4.4s (userspace) = 34.5s"):
            r = salud.arranque()
            self.assertEqual(r["estado"], "ok")
            self.assertEqual(r["valor"], "14.0 s (SO)")
            self.assertIn("Fast Boot", r["detalle"])

        with tempfile.TemporaryDirectory() as t:
            bat = Path(t) / "BAT0"
            bat.mkdir()
            (bat / "energy_full").write_text("42500000\n")
            (bat / "energy_full_design").write_text("47000000\n")
            (bat / "cycle_count").write_text("520\n")
            (bat / "charge_types").write_text("Standard [Long_Life]\n")
            idea = Path(t) / "ideapad_acpi" / "VPC2004:00"
            idea.mkdir(parents=True)
            (idea / "conservation_mode").write_text("1\n")

            orig_read = Path.read_text
            def fake_read(self, *args, **kwargs):
                if self.name == "charge_types":
                    raise OSError(22, "Invalid argument")
                return orig_read(self, *args, **kwargs)

            orig_glob = Path.glob
            def fake_glob(self, pattern):
                if str(self) == "/sys/class/power_supply":
                    return iter([bat])
                if str(self) == "/sys/bus/platform/drivers/ideapad_acpi":
                    return iter([idea / "conservation_mode"])
                return orig_glob(self, pattern)

            with patch.object(Path, "read_text", fake_read), patch.object(Path, "glob", fake_glob):
                rb = salud.bateria()
            self.assertEqual(rb["estado"], "ok")
            self.assertIn("Modo de conservación activo", rb["detalle"])

    def test_zswap_memoria_ia_y_reconstruir(self):
        orig_read = Path.read_text

        def fake_read(self, *args, **kwargs):
            s = str(self)
            if s == "/sys/module/zswap/parameters/enabled":
                return "Y\n"
            if s == "/proc/swaps":
                return "/dev/zram0 partition 12G 0 100\n"
            return orig_read(self, *args, **kwargs)

        with patch.object(Path, "read_text", fake_read):
            rz = salud.zswap_conflicto()
        self.assertEqual(rz["estado"], "aviso")
        self.assertIn("zswap + zram", rz["valor"])

        import sqlite3
        with tempfile.TemporaryDirectory() as t:
            db = Path(t) / "brujula" / "memoria.db"
            db.parent.mkdir(parents=True)
            con = sqlite3.connect(db)
            con.execute("CREATE TABLE trozos(id INTEGER PRIMARY KEY)")
            con.executemany("INSERT INTO trozos VALUES (?)", [(1,), (2,), (3,)])
            con.commit()
            con.close()
            with patch.dict(salud.os.environ, {"XDG_CACHE_HOME": t}):
                rm = salud.memoria_ia()
            self.assertEqual(rm["estado"], "ok")
            self.assertEqual(rm["valor"], "3 trozos")

        with patch.object(salud.shutil, "which", return_value="/usr/bin/checkrebuild"), \
                patch.object(salud, "sh", return_value="foreign\tpaquete-aur\n"):
            rr = salud.reconstruir()
        self.assertEqual(rr["estado"], "aviso")
        self.assertIn("1 por recompilar", rr["valor"])


class Respaldo(unittest.TestCase):
    def test_ejecuta_script_github(self):
        with tempfile.TemporaryDirectory() as t:
            script = Path(t) / "respaldo.sh"
            script.touch()
            with patch.object(respaldo, "RESPALDO", script), \
                    patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 0)) as ejecuta:
                self.assertEqual(respaldo.copiar(), 0)
            ejecuta.assert_called_once_with([str(script), "ahora"])

    def test_falla_si_falta_script(self):
        with patch.object(respaldo, "RESPALDO", Path("/no/existe/respaldo.sh")), redirect_stdout(io.StringIO()) as salida:
            self.assertEqual(respaldo.copiar(), 1)
        self.assertIn("respaldo.sh", salida.getvalue())

    def test_propaga_error_push(self):
        with tempfile.TemporaryDirectory() as t:
            script = Path(t) / "respaldo.sh"
            script.touch()
            with patch.object(respaldo, "RESPALDO", script), \
                    patch.object(subprocess, "run", return_value=subprocess.CompletedProcess([], 1)):
                self.assertEqual(respaldo.copiar(), 1)

    def test_estados_salud_respaldo(self):
        ahora = int(time.time())
        with patch.object(respaldo, "ultima_copia", return_value=ahora - 600), \
                patch.object(respaldo, "cambios_pendientes", return_value=0), \
                patch.object(respaldo, "commits_sin_subir", return_value=0):
            r = salud.respaldo()
        self.assertEqual(r["estado"], "ok")
        self.assertEqual(r["accion"]["texto"], "Subir a GitHub")

        with patch.object(respaldo, "ultima_copia", return_value=ahora - 600), \
                patch.object(respaldo, "cambios_pendientes", return_value=3), \
                patch.object(respaldo, "commits_sin_subir", return_value=1):
            r = salud.respaldo()
        self.assertEqual(r["estado"], "aviso")
        self.assertIn("3 archivos modificados", r["detalle"])
        self.assertIn("1 commit sin subir", r["detalle"])

        with patch.object(respaldo, "ultima_copia", return_value=0), \
                patch.object(respaldo, "cambios_pendientes", return_value=0), \
                patch.object(respaldo, "commits_sin_subir", return_value=0):
            r = salud.respaldo()
        self.assertEqual(r["estado"], "aviso")
        self.assertEqual(r["valor"], "sin registro")

    def test_sintaxis_scripts_sistema(self):
        raiz = Path(__file__).resolve().parents[1]
        for rel in [
            "instalar/optimizar-sistema.sh",
            "instalar/sistema-base.sh",
            "respaldo/respaldo.sh",
            "respaldo/instalar.sh",
            "hypr/.config/hypr/scripts/polkit-respaldo.sh",
            "hypr/.config/hypr/scripts/orion-bench.sh",
        ]:
            r = subprocess.run(["bash", "-n", str(raiz / rel)], capture_output=True, text=True)
            self.assertEqual(r.returncode, 0, msg=f"{rel}: {r.stderr}")


class Actualizar(unittest.TestCase):
    def test_pares_de_snap_pac(self):
        csv = "number,type,pre-number,date,description\n70,single,,2026-11-11 17:00:25,timeline\n" \
              "80,pre,,2026-11-12 09:00:00,pacman -Syu\n81,post,80,2026-11-12 09:03:00,linux systemd\n" \
              "82,pre,,2026-11-12 09:03:10,pacman -U\n83,post,82,2026-11-12 09:03:20,paquete-aur\n"
        with patch.object(actualizar, "sh", lambda a, timeout=30: csv):
            self.assertEqual([(p[0], p[1]) for p in actualizar.snapshots_pacman()], [(80, 81), (82, 83)])

    def test_deshacer_pide_confirmacion(self):
        with tempfile.TemporaryDirectory() as t:
            reg = Path(t) / "a.jsonl"
            reg.write_text(json.dumps({"fecha": int(time.time()), "pre": 80, "post": 83}) + "\n")
            llamadas = []
            with patch.object(actualizar, "REGISTRO", reg), patch.object(actualizar, "sh", lambda a, timeout=30: ""), \
                    patch("builtins.input", lambda *_: "si"), patch.object(actualizar.subprocess, "run", lambda *a, **k: llamadas.append(a)):
                self.assertEqual(actualizar.deshacer(), 1)   # «si» no basta: hay que escribir DESHACER
            self.assertEqual(llamadas, [])


class ReabrirYJornada(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.p = [patch.object(b, "ESTADO", Path(self.tmp.name)), patch.object(b, "osd", lambda *a: None)]
        for x in self.p:
            x.start()

    def tearDown(self):
        for x in reversed(self.p):
            x.stop()
        self.tmp.cleanup()

    def test_reabre_la_ultima_valida(self):
        b.atomico(b.ESTADO / "cerradas.json", [
            {"clase": "kitty", "nombre": "kitty", "ws": 2, "argv": ["kitty"], "flotante": False},
            {"clase": "rara", "nombre": "x", "ws": 99, "argv": ["sh"]}])
        enviados = []
        with patch.object(b, "despachar", enviados.append), patch.object(b.shutil, "which", lambda x: "/usr/bin/" + x):
            r = b.reabrir()
        self.assertIn("espacio 2", r["mensaje"])
        self.assertEqual(enviados, ['hl.dsp.exec_cmd("kitty", {workspace="2"})'])
        self.assertEqual(b.leer_json(b.ESTADO / "cerradas.json", None), [])

    def test_jornada_avisa_una_vez_y_respeta_posponer(self):
        hilos = []
        cfg = {"activa": True, "hora": "00:00", "dias": []}
        with patch.object(b, "jornada_cfg", lambda: cfg), patch.object(b.threading, "Thread", lambda target, daemon: hilos.append(target) or type("T", (), {"start": lambda s: None})()):
            b.revisar_jornada(False, False)
            b.revisar_jornada(False, False)
            self.assertEqual(len(hilos), 1)
            e = b.jornada_estado()
            e["posponer"] = int(time.time()) - 1   # pasaron los 15 min
            b.atomico(b.ESTADO / "jornada.json", e)
            b.revisar_jornada(False, False)
            self.assertEqual(len(hilos), 2)
            b.revisar_jornada(False, True)          # con un juego abierto no molesta
            self.assertEqual(len(hilos), 2)

    def test_por_la_manana_vuelve_todo(self):
        ayer = (dt.date.today() - dt.timedelta(days=1)).isoformat()
        b.atomico(b.ESTADO / "jornada.json", {"cerrada": True, "dia": ayer, "brillo_previo": 60})
        ordenes = []
        with patch.object(b, "lanzar", ordenes.append), patch.object(b, "ejecutar", lambda a, t=4: ordenes.append(a) or ""), \
                patch.object(b, "jornada_cfg", lambda: {"activa": True, "hora": "23:00"}):
            if dt.datetime.now().hour >= 5:
                b.revisar_jornada(False, False)
                self.assertIn(["brightnessctl", "-q", "set", "60%"], ordenes)
                self.assertIn(["qs", "ipc", "call", "notificaciones", "motivo", "jornada", "false"], ordenes)
                self.assertFalse(b.jornada_estado()["cerrada"])


if __name__ == "__main__":
    unittest.main()
