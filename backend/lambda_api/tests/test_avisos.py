"""Pruebas de los avisos al celular (tarea 60), sin AWS."""

import json
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
import avisos as A  # noqa: E402

SUB = {"endpoint": "https://fcm.googleapis.com/fcm/send/abc", "keys": {"p256dh": "BPx", "auth": "k1"}}
QUIEN = {"usuario": "jefe", "grupo": "jefe", "locales": ["local1"]}


class ClienteFalso:
    def __init__(self, falla=False):
        self.llamadas, self.falla = [], falla

    def invoke(self, **kw):
        if self.falla:
            raise RuntimeError("sin permiso")
        self.llamadas.append(kw)


class PruebasAvisos(unittest.TestCase):
    def test_valida_suscripcion_correcta(self):
        sub, problema = A.validar({"suscripcion": SUB})
        self.assertIsNone(problema)
        self.assertEqual(sub["endpoint"], SUB["endpoint"])

    def test_rechaza_endpoint_no_https_o_sin_llaves(self):
        self.assertIsNotNone(A.validar({"suscripcion": {**SUB, "endpoint": "http://x"}})[1])
        self.assertIsNotNone(A.validar({"suscripcion": {"endpoint": SUB["endpoint"], "keys": {}}})[1])
        self.assertIsNotNone(A.validar({})[1])

    def test_mismo_celular_misma_clave(self):
        self.assertEqual(A.id_suscripcion(SUB["endpoint"]), A.id_suscripcion(SUB["endpoint"]))
        self.assertNotEqual(A.id_suscripcion(SUB["endpoint"]), A.id_suscripcion(SUB["endpoint"] + "2"))

    def test_item_guarda_sedes_del_usuario(self):
        item = A.item_suscripcion(SUB, QUIEN)
        self.assertEqual(item["locales"], ["local1"])
        self.assertEqual(item["tipo"], "suscripcion")
        self.assertEqual(json.loads(item["suscripcion"])["keys"]["auth"], "k1")

    def test_alerta_nueva_solo_si_no_existia(self):
        self.assertTrue(A.es_nueva({}))
        self.assertTrue(A.es_nueva(None))
        self.assertFalse(A.es_nueva({"Attributes": {"estado": "activa"}}))

    def test_solo_avisa_alertas_recientes(self):
        from datetime import datetime, timezone
        ahora = datetime(2026, 12, 12, 23, 0, tzinfo=timezone.utc)
        self.assertTrue(A.es_reciente("2026-12-12T22:00:00Z", ahora))
        self.assertFalse(A.es_reciente("2026-12-10T22:00:00Z", ahora))  # corte largo o reenvío de historia
        self.assertFalse(A.es_reciente(None, ahora))

    def test_envio_asincrono_y_nunca_falla(self):
        A.FUNCION_AVISOS = "induplac-avisos"
        c = ClienteFalso()
        self.assertTrue(A.pedir_envio(c, {"local_id": "local1", "variable": "uv_index"}))
        self.assertEqual(c.llamadas[0]["InvocationType"], "Event")
        self.assertFalse(A.pedir_envio(ClienteFalso(falla=True), {"local_id": "local1"}))
        A.FUNCION_AVISOS = ""
        self.assertFalse(A.pedir_envio(ClienteFalso(), {"local_id": "local1"}))


if __name__ == "__main__":
    unittest.main()
