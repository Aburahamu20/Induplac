"""
Pruebas de la recuperación Edge ↔ nube (tarea 66), sin AWS: la nube es una función falsa.

Correr local (desde la carpeta edge/):  py -m unittest discover -s tests -v
"""

import os
import sys
import tempfile
import unittest
from datetime import datetime, timedelta, timezone
from pathlib import Path

os.environ.setdefault("DB", os.path.join(tempfile.mkdtemp(), "prueba.db"))
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

import config  # noqa: E402
import db  # noqa: E402
import recuperar  # noqa: E402
import reglas  # noqa: E402

AHORA = datetime(2025, 3, 1, 12, 0, tzinfo=timezone.utc)


def intervalo(local, t, kw=40.0, hh=1234):
    return {"local_id": local, "inicio_intervalo": t.strftime("%Y-%m-%dT%H:%M:%SZ"), "energia_kw": kw,
            "hh_sin_incidentes": hh}


class NubeFalsa:
    """Responde GET /edge/historia con un intervalo por hora dentro del rango pedido."""

    def __init__(self, local):
        self.local, self.pedidos = local, []

    def __call__(self, metodo, ruta, cuerpo=None):
        self.pedidos.append((metodo, ruta, cuerpo))
        if metodo == "POST":
            return {"recibidos": len(cuerpo["records"])}
        from urllib.parse import parse_qs, urlparse
        q = {k: v[0] for k, v in parse_qs(urlparse(ruta).query).items()}
        d = datetime.fromisoformat(q["desde"].replace("Z", "+00:00"))
        h = datetime.fromisoformat(q["hasta"].replace("Z", "+00:00"))
        filas, t, n = [], d, 0
        while t < h:
            n += 1
            filas.append(intervalo(self.local, t, hh=1000 + n))
            t += timedelta(hours=1)
        alertas = [{"id": f"{self.local}:uv_index:{filas[0]['inicio_intervalo']}", "local_id": self.local,
                    "variable": "uv_index", "valor": 9.5, "umbral": 8, "regla": "uv",
                    "inicio_intervalo": filas[0]["inicio_intervalo"], "estado": "reconocida"}] if filas else []
        return {"intervalos": filas, "alertas": alertas}


def limpiar(local):
    db.ejecutar("DELETE FROM intervalos_15min WHERE local_id=? AND inicio_intervalo LIKE '2025-%'", (local,))
    db.ejecutar("DELETE FROM alertas_local WHERE local_id=? AND inicio_intervalo LIKE '2025-%'", (local,))
    db.ejecutar("DELETE FROM hh_historicas")
    db.ejecutar("DELETE FROM contadores")


class PruebasVentanas(unittest.TestCase):
    def test_cubre_29_dias_de_a_7_sin_huecos(self):
        v = list(recuperar.ventanas(AHORA))
        self.assertEqual(len(v), 5)
        self.assertEqual(v[-1][1], "2025-03-01T12:00:00Z")
        for (_, fin), (ini, _) in zip(v, v[1:]):
            self.assertEqual(fin, ini)


class PruebasEdgeNuevo(unittest.TestCase):
    def setUp(self):
        limpiar("local9")

    tearDown = setUp

    def test_baja_historia_marcada_como_sincronizada(self):
        self.assertTrue(db.base_vacia("local9"))
        r = recuperar.descargar_historia(NubeFalsa("local9"), "local9", AHORA)
        self.assertEqual(r["intervalos"], 29 * 24)
        self.assertFalse(db.base_vacia("local9"))
        self.assertEqual(db.contar_pendientes("local9"), 0)  # no se devuelve nada a la nube
        self.assertEqual(db.alertas("local9")[0]["estado"], "reconocida")

    def test_no_pisa_lo_que_el_edge_ya_tenia(self):
        t = datetime(2025, 2, 28, 10, tzinfo=timezone.utc)
        db.guardar_intervalo("local9", t.strftime("%Y-%m-%dT%H:%M:%SZ"), intervalo("local9", t, kw=99.0))
        recuperar.descargar_historia(NubeFalsa("local9"), "local9", AHORA)
        self.assertEqual(db.intervalo("local9", t.strftime("%Y-%m-%dT%H:%M:%SZ"))["energia_kw"], 99.0)

    def test_horas_hombre_continuan_desde_la_nube(self):
        limpiar("local1")
        try:
            recuperar.descargar_historia(NubeFalsa("local1"), "local1", AHORA)
            ts = int(AHORA.timestamp())
            self.assertEqual(reglas.hh_sin_incidentes("local1", ts), 1024)  # último valor (última ventana: 24 h)
            db.sumar_hh("local1", ts, 18)
            db.sumar_hh("local1", ts + 60, 18)  # y siguen sumando
            self.assertAlmostEqual(reglas.hh_sin_incidentes("local1", ts + 60), 1024.3)
        finally:
            limpiar("local1")

    def test_sin_enlace_reintenta_despues(self):
        class Enlace:
            estado = "offline"
            def _pedir(self, *a):
                raise OSError("sin internet")
        config.AWS_API_URL = config.AWS_API_URL or "https://ejemplo"
        r = recuperar.RestauradorInicial(["local9"])
        r.intentar(Enlace())  # offline: no intenta
        Enlace.estado = "online"
        r.intentar(Enlace())  # falla: queda pendiente
        self.assertEqual(r.pendientes, ["local9"])


class PruebasReenviar(unittest.TestCase):
    def setUp(self):
        limpiar("local9")
        for h in range(120):
            t = datetime(2025, 2, 1, tzinfo=timezone.utc) + timedelta(minutes=15 * h)
            db.guardar_intervalo("local9", t.strftime("%Y-%m-%dT%H:%M:%SZ"), intervalo("local9", t))

    tearDown = lambda self: limpiar("local9")  # noqa: E731

    def test_reenvia_en_lotes_como_carga_historica(self):
        nube = NubeFalsa("local9")
        r = recuperar.reenviar(nube, "local9", "2025-02-01")
        self.assertEqual(r["intervalos"], 120)
        posts = [c for m, _, c in nube.pedidos if m == "POST"]
        self.assertEqual([len(c["records"]) for c in posts], [50, 50, 20])
        self.assertTrue(all(c["historico"] for c in posts))  # la nube no recalcula alertas ni avisa

    def test_respeta_la_fecha_desde(self):
        r = recuperar.reenviar(NubeFalsa("local9"), "local9", "2025-02-02")
        self.assertEqual(r["intervalos"], 24)  # 120 intervalos = 30 h: solo 6 h caen el día 2


if __name__ == "__main__":
    unittest.main()
