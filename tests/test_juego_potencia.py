"""Lógica de seguridad de potencia/juego-potencia: solo sube con juego, cargador y temperatura baja."""
import os
import pathlib
import subprocess
import tempfile
import unittest

SCRIPT = pathlib.Path(__file__).resolve().parent.parent / "potencia" / "juego-potencia"


def decidir(juego, ac, temp, cortado=0, perfil_perf=None):
    args = ["bash", str(SCRIPT), "decidir", str(juego), str(ac), str(temp), str(cortado)]
    if perfil_perf is not None:
        args.append(str(perfil_perf))
    salida = subprocess.run(args,
                            capture_output=True, text=True, check=True,
                            env={**os.environ, "JUEGO_POTENCIA_CONFIG": "/nonexistent"}).stdout.split()
    return salida[0], int(salida[1])


class Decidir(unittest.TestCase):
    def test_solo_sube_con_las_tres_condiciones(self):
        self.assertEqual(decidir(1, 1, 60), ("subir", 0))
        for juego, ac in ((0, 1), (1, 0), (0, 0)):
            self.assertEqual(decidir(juego, ac, 60)[0], "fabrica", (juego, ac))

    def test_perfil_performance_sube_con_cargador_y_respeta_calor(self):
        self.assertEqual(decidir(0, 1, 60, perfil_perf=1), ("subir", 0))
        self.assertEqual(decidir(0, 0, 60, perfil_perf=1), ("fabrica", 0))
        self.assertEqual(decidir(0, 1, 85, perfil_perf=1), ("fabrica", 1))
        self.assertEqual(decidir(0, 1, 78, cortado=1, perfil_perf=1), ("fabrica", 1))
        self.assertEqual(decidir(0, 1, 77, cortado=1, perfil_perf=1), ("subir", 0))

    def test_corte_por_calor_y_reanudacion_con_histeresis(self):
        self.assertEqual(decidir(1, 1, 85), ("fabrica", 1))
        self.assertEqual(decidir(1, 1, 84, cortado=1), ("fabrica", 1))   # aún caliente tras el corte
        self.assertEqual(decidir(1, 1, 78, cortado=1), ("fabrica", 1))
        self.assertEqual(decidir(1, 1, 77, cortado=1), ("subir", 0))     # ya enfrió

    def test_temperatura_ilegible_no_sube(self):
        self.assertEqual(decidir(1, 1, 999)[0], "fabrica")

    def test_estado_sin_servicio_no_necesita_root(self):
        r = subprocess.run(["bash", str(SCRIPT), "estado"], capture_output=True, text=True,
                           env={**os.environ, "JUEGO_POTENCIA_ESTADO": "/nonexistent"})
        self.assertEqual(r.returncode, 0)
        self.assertIn("no está en marcha", r.stdout)

    def test_estado_con_archivo_simulado(self):
        with tempfile.TemporaryDirectory() as tmp:
            estado = pathlib.Path(tmp) / "estado"
            estado.write_text("accion=subir\ntemperatura=65\ngpu_gestionada=1\n")
            r = subprocess.run(["bash", str(SCRIPT), "estado"], capture_output=True, text=True, check=True,
                               env={**os.environ, "JUEGO_POTENCIA_ESTADO": str(estado)})
            self.assertIn("accion=subir", r.stdout)
            self.assertIn("gpu_gestionada=1", r.stdout)

    def test_sintaxis_bash_valida(self):
        r = subprocess.run(["bash", "-n", str(SCRIPT)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stderr)

    def test_limites_por_defecto_y_validacion_config(self):
        with tempfile.TemporaryDirectory() as tmp:
            cfg = pathlib.Path(tmp) / "juego-potencia"
            r = subprocess.run(["bash", str(SCRIPT), "limites"], capture_output=True, text=True, check=True,
                               env={**os.environ, "JUEGO_POTENCIA_CONFIG": str(cfg)})
            self.assertEqual(r.stdout.split(), ["22000", "25000", "28000", "90", "85", "78"])

            cfg.write_text("STAPM=24000\nSLOW=26000\nFAST=29000\nTCTL=92\nCORTE=88\nREANUDAR=80\n")
            r = subprocess.run(["bash", str(SCRIPT), "limites"], capture_output=True, text=True, check=True,
                               env={**os.environ, "JUEGO_POTENCIA_CONFIG": str(cfg)})
            self.assertEqual(r.stdout.split(), ["24000", "26000", "29000", "92", "88", "80"])

            # Fuera de rango y REANUDAR >= CORTE se ignoran de forma segura
            cfg.write_text("STAPM=99999\nFAST=100\nTCTL=120\nCORTE=80\nREANUDAR=85\n")
            r = subprocess.run(["bash", str(SCRIPT), "limites"], capture_output=True, text=True, check=True,
                               env={**os.environ, "JUEGO_POTENCIA_CONFIG": str(cfg)})
            self.assertEqual(r.stdout.split(), ["22000", "25000", "28000", "90", "85", "78"])


if __name__ == "__main__":
    unittest.main()
