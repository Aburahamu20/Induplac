"""Pruebas del respaldo a us-west-2 y de la restauración (tarea 65), sin AWS."""

import os
import sys
import unittest
from datetime import datetime, timezone

AQUI = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(AQUI))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.dirname(AQUI)), "scripts"))
import lambda_function as R  # noqa: E402
import restaurar_respaldo as X  # noqa: E402

DESCRIPCION = {"Table": {
    "TableName": "induplac-intervalos", "TableStatus": "ACTIVE", "ItemCount": 10,
    "KeySchema": [{"AttributeName": "local_id", "KeyType": "HASH"}, {"AttributeName": "inicio_intervalo", "KeyType": "RANGE"}],
    "AttributeDefinitions": [{"AttributeName": "local_id", "AttributeType": "S"}, {"AttributeName": "inicio_intervalo", "AttributeType": "S"}],
    "ProvisionedThroughput": {"ReadCapacityUnits": 0, "WriteCapacityUnits": 0},
}}


class PruebasRespaldo(unittest.TestCase):
    def test_esquema_solo_lo_necesario_para_crear(self):
        e = R.esquema_para_crear(DESCRIPCION)
        self.assertEqual(e["TableName"], "induplac-intervalos")
        self.assertEqual(e["BillingMode"], "PAY_PER_REQUEST")
        self.assertNotIn("ItemCount", e)
        self.assertNotIn("GlobalSecondaryIndexes", e)

    def test_carpeta_por_dia(self):
        self.assertEqual(R.carpeta(datetime(2026, 12, 12, tzinfo=timezone.utc)), "respaldos/2026-12-12/")

    def test_ida_y_vuelta_sin_perder_tipos(self):
        items = [{"local_id": {"S": "local1"}, "energia_kw": {"N": "38.5"}, "nota": {"S": "ñandú ✓"}}] * 3
        self.assertEqual(X.leer_lineas(R.comprimir_lineas(items)), items)

    def test_usuario_sin_contrasena(self):
        u = {"Username": "jefe", "Enabled": True, "Attributes": [{"Name": "email", "Value": "j@x.cl"}, {"Name": "custom:sede", "Value": "planta"}]}
        r = R.usuario_resumido(u, ["jefe"])
        self.assertEqual(r, {"usuario": "jefe", "correo": "j@x.cl", "sede": "planta", "grupos": ["jefe"], "activo": True})


class PruebasRestaurar(unittest.TestCase):
    def test_elige_el_respaldo_mas_reciente(self):
        self.assertEqual(X.fecha_mas_reciente(["respaldos/2026-12-12/", "respaldos/2026-12-10/"]), "2026-12-12")
        self.assertIsNone(X.fecha_mas_reciente([]))

    def test_lotes_de_25(self):
        self.assertEqual([len(l) for l in X.lotes(list(range(60)))], [25, 25, 10])

    def test_sufijo_no_cambia_el_original(self):
        e = R.esquema_para_crear(DESCRIPCION)
        d = X.esquema_destino(e, "simulacro")
        self.assertEqual(d["TableName"], "induplac-intervalos-simulacro")
        self.assertEqual(e["TableName"], "induplac-intervalos")

    def test_clave_temporal_cumple_la_politica(self):
        for _ in range(50):
            c = X.clave_temporal()
            self.assertGreaterEqual(len(c), 12)
            self.assertTrue(any(x.isupper() for x in c) and any(x.islower() for x in c) and any(x.isdigit() for x in c))
            self.assertTrue(any(x in "!#%*+-=?" for x in c))


if __name__ == "__main__":
    unittest.main()
