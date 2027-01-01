"""Almacenamiento: limpiar solo lo que se regenera, nunca lo que usan el agente o el dictado."""
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "hypr/.config/hypr/scripts"))
import almacenamiento as al  # noqa: E402


class Almacenamiento(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name)
        self.p = [patch.object(al, "HOME", self.home), patch.object(al, "CACHE", self.home / ".cache"),
                  patch.object(al, "PAPELERA", self.home / ".local/share/Trash")]
        for x in self.p:
            x.start()

    def tearDown(self):
        for x in reversed(self.p):
            x.stop()
        self.tmp.cleanup()

    def archivo(self, ruta, bytes_=10):
        f = self.home / ruta
        f.parent.mkdir(parents=True, exist_ok=True)
        f.write_bytes(b"x" * bytes_)
        return f

    def test_limpiar_cache_no_toca_agente_dictado_ni_memoria(self):
        for seguro in ("pip/a", "yay/b", "go-build/c", "thumbnails/d"):
            self.archivo(".cache/" + seguro)
        intocables = [self.archivo(".cache/" + x) for x in ("ms-playwright/chrome", "whisper/modelo.pt", "brujula/memoria.db", "cliphist/db")]
        r = al.limpiar("cache")
        self.assertTrue(r["ok"])
        self.assertTrue(all(f.exists() for f in intocables))
        self.assertFalse((self.home / ".cache/pip").exists())

    def test_opera_abierto_no_se_limpia(self):
        self.archivo(".cache/opera-gx/Default/Cache/x")
        with patch.object(al, "corriendo", return_value=True):
            with self.assertRaises(OSError):
                al.limpiar("opera")
        self.assertTrue((self.home / ".cache/opera-gx/Default/Cache/x").exists())

    def test_opera_cerrado_se_limpia(self):
        self.archivo(".cache/opera-gx/Default/Cache/x")
        with patch.object(al, "corriendo", return_value=False):
            r = al.limpiar("opera")
        self.assertTrue(r["ok"])
        self.assertFalse((self.home / ".cache/opera-gx/Default").exists())

    def test_firefox_abierto_no_se_limpia(self):
        self.archivo(".cache/mozilla/firefox/cache2/x")
        with patch.object(al, "corriendo", return_value=True):
            with self.assertRaises(OSError):
                al.limpiar("firefox")
        self.assertTrue((self.home / ".cache/mozilla/firefox/cache2/x").exists())

    def test_grandes_solo_en_carpetas_visibles(self):
        with patch.object(al, "MINIMO_GRANDE", 1000):
            self.archivo("Downloads/instalador.iso", 5000)
            self.archivo(".local/share/app/version.bin", 9000)
            self.archivo(".cache/grande.bin", 9000)
            self.archivo("Downloads/pequeno.txt", 10)
            self.assertEqual([Path(x["ruta"]).name for x in al.grandes()], ["instalador.iso"])

    def test_a_papelera_solo_dentro_de_home(self):
        with self.assertRaises(ValueError):
            al.a_papelera("/etc/hostname")
        with patch.object(al.subprocess, "run") as run:
            run.return_value.returncode = 0
            f = self.archivo("Downloads/viejo.zip")
            self.assertTrue(al.a_papelera(str(f))["ok"])
            self.assertEqual(run.call_args.args[0][:2], ["gio", "trash"])

    def test_estado_suma_y_ordena(self):
        self.archivo("Downloads/a", 3000)
        with patch.object(al, "snapshots", return_value=3), patch.object(al, "corriendo", return_value=False):
            d = al.estado()
        self.assertEqual(d["categorias"][-1]["id"], "otros")
        self.assertTrue(any(c["id"] == "descargas" and c["bytes"] >= 3000 for c in d["categorias"]))
        orden_terminal = [c["accion"]["orden"] for c in d["categorias"] if c.get("accion", {}).get("tipo") == "terminal"]
        self.assertTrue(all(o.startswith("sudo ") for o in orden_terminal))   # lo de administrador va a la terminal


# ── Pruebas de disco_estudio.py (Estudio de Almacenamiento) ─────────────────
import disco_estudio as de  # noqa: E402
import json  # noqa: E402
import os  # noqa: E402


class _DiscoTempMixin:
    def _mk_home(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.home = Path(self.tmp.name) / "home"
        self.home.mkdir()
        self.cache = self.home / ".cache"
        self.cache.mkdir()
        self.trash = self.home / ".local/share/Trash"
        (self.trash / "files").mkdir(parents=True)
        (self.trash / "info").mkdir(parents=True)

    def _write(self, rel, data=b"x" * 1024):
        p = self.home / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(data)
        return p


class DiscoEstudioGuardrailsTest(_DiscoTempMixin, unittest.TestCase):
    def setUp(self):
        self._mk_home()

    def tearDown(self):
        self.tmp.cleanup()

    def test_rutas_criticas_bloqueadas(self):
        for crit in ("/", "/boot", "/etc", "/etc/hosts", "/usr", "/usr/bin", "/bin", "/lib", "/var", "/var/log", "/proc", "/sys", "/dev", "/run"):
            prot, _ = de.es_ruta_protegida(crit, home=self.home)
            self.assertTrue(prot, f"Debió bloquear {crit}")
        # La raíz de $HOME también está protegida
        self.assertTrue(de.es_ruta_protegida(self.home, home=self.home)[0])
        # Path traversal intentando salir de $HOME
        self.assertTrue(de.es_ruta_protegida(self.home / "../..", home=self.home)[0])
        # Symlink dentro de $HOME apuntando a /etc
        enlace = self.home / "link_etc"
        enlace.symlink_to("/etc")
        self.assertTrue(de.es_ruta_protegida(enlace, home=self.home)[0])

    def test_mover_a_papelera_respeta_guardrails_y_dry_run(self):
        res_sys = de.mover_a_papelera("/etc/hostname", home=self.home)
        self.assertFalse(res_sys["ok"])
        self.assertTrue(res_sys.get("protegida"))

        res_home = de.mover_a_papelera(self.home, home=self.home)
        self.assertFalse(res_home["ok"])
        self.assertTrue(res_home.get("protegida"))

        f = self._write("Downloads/doc.pdf", b"PDF" * 100)
        res_dry = de.mover_a_papelera(f, dry_run=True, home=self.home, trash_dir=self.trash)
        self.assertTrue(res_dry["ok"])
        self.assertTrue(res_dry.get("dry_run"))
        self.assertTrue(f.exists())

        with patch.object(de.shutil, "which", return_value="/usr/bin/gio"), \
             patch.object(de, "_run", return_value=(0, "", "")) as mock_run:
            res_ok = de.mover_a_papelera(f, dry_run=False, home=self.home, trash_dir=self.trash)
        self.assertTrue(res_ok["ok"])
        self.assertEqual(mock_run.call_args.args[0][:3], ["gio", "trash", "--"])


class DiscoEstudioCalculoTest(_DiscoTempMixin, unittest.TestCase):
    def setUp(self):
        self._mk_home()

    def tearDown(self):
        self.tmp.cleanup()

    def test_explorar_tamanos_symlinks_y_hardlinks(self):
        self._write("docs/a.bin", b"a" * 4096)
        self._write("docs/sub/b.bin", b"b" * 8192)
        self._write("video.mp4", b"v" * 20480)

        # Symlink circular hacia directorio padre (no debe entrar en bucle ni inflar tamaño)
        (self.home / "docs/bucle").symlink_to(self.home)

        # Hardlink al archivo de 8192 B (no debe contarse doble)
        os.link(self.home / "docs/sub/b.bin", self.home / "docs/sub/b_hard.bin")

        res = de.explorar_ruta(self.home, home=self.home)
        self.assertTrue(res["ok"])
        nombres = [h["nombre"] for h in res["hijos"]]
        self.assertIn("video.mp4", nombres)
        self.assertIn("docs", nombres)
        self.assertEqual(res["total_elementos"], 3)
        self.assertAlmostEqual(sum(h["porcentaje"] for h in res["hijos"]), 100.0, delta=0.5)
        self.assertEqual(res["archivos_pesados"][0]["nombre"], "video.mp4")
        # Breadcrumbs desde ~
        self.assertEqual(res["breadcrumbs"][0]["nombre"], "~")


class DiscoEstudioDuplicadosTest(_DiscoTempMixin, unittest.TestCase):
    def setUp(self):
        self._mk_home()

    def tearDown(self):
        self.tmp.cleanup()

    def test_deteccion_tres_fases_y_ahorro(self):
        head = b"H" * 9000
        tail = b"T" * 9000
        mid_a = b"1" * 2000
        mid_b = b"2" * 2000

        # Mismos extremos, distinto centro (descartado en fase 3 SHA-256)
        self._write("a/ext_1.bin", head + mid_a + tail)
        self._write("b/ext_2.bin", head + mid_b + tail)

        # Duplicados reales (3 copias de 20000 B -> ahorro 40000 B)
        dup_data = head + mid_a + tail + b"Z" * 1000
        self._write("c/dup1.bin", dup_data)
        self._write("d/dup2.bin", dup_data)
        self._write("e/dup3.bin", dup_data)

        # Symlink a dup1 (ignorado)
        (self.home / "e/link_dup.bin").symlink_to(self.home / "c/dup1.bin")

        # Tamaño distinto (descartado en fase 1)
        self._write("f/unico.bin", b"U" * 5000)

        res = de.buscar_duplicados(self.home, min_bytes=1024, home=self.home)
        self.assertTrue(res["ok"])
        self.assertEqual(res["total_grupos"], 1)
        self.assertEqual(res["grupos"][0]["copias"], 3)
        self.assertEqual(res["ahorro_potencial"], len(dup_data) * 2)


class DiscoEstudioLimpiezaTest(_DiscoTempMixin, unittest.TestCase):
    def setUp(self):
        self._mk_home()

    def tearDown(self):
        self.tmp.cleanup()

    def test_escaneo_y_limpieza_respetan_intocables_y_dry_run(self):
        self._write(".local/share/Trash/files/viejo.txt", b"x" * 2048)
        self._write(".cache/thumbnails/large/thumb.png", b"t" * 4096)
        self._write(".cache/mesa_shader_cache/shader.bin", b"m" * 3072)
        self._write(".cache/yay/pkg-foo/pkg-foo-1.0.pkg.tar.zst", b"y" * 5120)
        self._write(".cache/yay/completion.cache", b"keep")
        self._write(".cache/go-build/ab/cd", b"g" * 1024)

        intocables = [
            self._write(".cache/ms-playwright/chrome", b"keep"),
            self._write(".cache/whisper/model.pt", b"keep"),
            self._write(".cache/brujula/memoria.db", b"keep"),
            self._write(".cache/cliphist/db", b"keep"),
            self._write(".cache/opera-gx/Default/Cache/x", b"keep"),
            self._write(".cache/mozilla/firefox/cache2/x", b"keep"),
        ]

        scan = de.escanear_limpieza(home=self.home, cache=self.cache, trash=self.trash, detectar_sistema=False)
        self.assertTrue(scan["ok"])
        ids = {it["id"]: it for it in scan["items"]}
        self.assertGreater(ids["papelera"]["bytes"], 0)
        self.assertGreater(ids["cache_miniaturas"]["bytes"], 0)
        self.assertGreater(ids["yay_cache"]["bytes"], 0)
        self.assertGreater(ids["dev_go"]["bytes"], 0)

        # Dry-run no borra nada
        dry = de.ejecutar_limpieza(["papelera", "cache_miniaturas", "cache_apps_seguro", "yay_cache", "dev_go"],
                                   dry_run=True, home=self.home, cache=self.cache, trash=self.trash)
        self.assertTrue(dry["ok"])
        self.assertTrue((self.home / ".cache/thumbnails/large/thumb.png").exists())

        # Limpieza real en directorio temporal
        real = de.ejecutar_limpieza(["papelera", "cache_miniaturas", "cache_apps_seguro", "yay_cache", "dev_go"],
                                    dry_run=False, home=self.home, cache=self.cache, trash=self.trash)
        self.assertTrue(real["ok"])
        self.assertFalse((self.home / ".cache/thumbnails/large/thumb.png").exists())
        self.assertFalse((self.home / ".cache/yay/pkg-foo/pkg-foo-1.0.pkg.tar.zst").exists())
        self.assertTrue((self.home / ".cache/yay/completion.cache").exists())
        self.assertTrue(all(f.exists() for f in intocables))

    def test_pkexec_cancelado_limpiamente(self):
        with patch.object(de.shutil, "which", return_value="/usr/bin/pkexec"), \
             patch.object(de, "_run", return_value=(126, "", "Dismissed")):
            res = de.ejecutar_limpieza(["pacman_cache", "journal_logs"], dry_run=False,
                                       home=self.home, cache=self.cache, trash=self.trash)
        self.assertFalse(res["ok"])
        self.assertTrue(res.get("cancelado"))


class DiscoEstudioSaludTest(_DiscoTempMixin, unittest.TestCase):
    def setUp(self):
        self._mk_home()

    def tearDown(self):
        self.tmp.cleanup()

    def test_archivos_gigantes_excluyen_cache_y_symlinks(self):
        self._write("Downloads/iso.img", b"I" * 20000)
        self._write(".cache/big.bin", b"C" * 30000)
        (self.home / "Downloads/iso_link.img").symlink_to(self.home / "Downloads/iso.img")
        res = de.buscar_archivos_gigantes(home=self.home, min_bytes=10000, limite=10)
        self.assertEqual([x["nombre"] for x in res], ["iso.img"])

    def test_parsear_discos_filtra_zram_y_lee_hwmon(self):
        sys_root = Path(self.tmp.name) / "sys"
        hw = sys_root / "class/block/nvme0n1/device/hwmon3"
        hw.mkdir(parents=True)
        (hw / "temp1_label").write_text("Composite")
        (hw / "temp1_input").write_text("38500")
        (hw / "temp1_crit").write_text("85000")

        sample_lsblk = [
            {"name": "zram0", "path": "/dev/zram0", "type": "disk", "size": 8000, "fstype": "swap", "mountpoints": ["[SWAP]"]},
            {
                "name": "nvme0n1", "path": "/dev/nvme0n1", "type": "disk", "size": 500000000000,
                "model": "TEST NVME", "tran": "nvme", "rm": False, "hotplug": False,
                "children": [
                    {"name": "nvme0n1p2", "path": "/dev/nvme0n1p2", "type": "part", "size": 499000000000, "fstype": "ext4", "mountpoints": ["/"]}
                ],
            },
            {
                "name": "sda", "path": "/dev/sda", "type": "disk", "size": 32000000000,
                "model": "USB KEY", "tran": "usb", "rm": True, "hotplug": True,
                "children": [
                    {"name": "sda1", "path": "/dev/sda1", "type": "part", "size": 32000000000, "fstype": "vfat", "mountpoints": []}
                ],
            },
        ]
        parsed = de.parsear_discos(sample_lsblk, sys_root=sys_root, uso_override={"/": (499000000000, 420000000000, 79000000000)})
        nombres = [d["name"] for d in parsed["discos"]]
        self.assertEqual(nombres, ["nvme0n1", "sda"])
        nvme = parsed["discos"][0]
        self.assertEqual(nvme["temperatura_c"], 38.5)
        self.assertFalse(nvme["puede_expulsar"])
        self.assertEqual(parsed["principal"]["alerta"], "aviso")
        usb = parsed["discos"][1]
        self.assertTrue(usb["puede_expulsar"])
        self.assertTrue(usb["particiones"][0]["puede_montar"])

    def test_snapshots_degradacion_limpia_sin_herramientas(self):
        with patch.object(de.shutil, "which", return_value=None), \
             patch.object(de.Path, "is_dir", return_value=False):
            snaps = de.detectar_snapshots()
        self.assertFalse(snaps["aplica"])
        self.assertEqual(snaps["snapshots"], [])


if __name__ == "__main__":
    unittest.main()
