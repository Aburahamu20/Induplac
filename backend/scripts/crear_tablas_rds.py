"""
Crea las tablas de configuración de Induplac IoT en RDS PostgreSQL
y carga datos de ejemplo.

RDS guarda solo CONFIGURACIÓN (decisión 2026-10-19):
  - locales y dispositivos (catálogo)
  - umbrales de alerta por local y variable
  - permisos por usuario (enlazados al usuario de Cognito)
Las lecturas y las alertas siguen en DynamoDB; las cuentas y el MFA, en Cognito.

Uso (Windows, desde la carpeta donde está este archivo):
  py -m pip install "psycopg[binary]"
  py crear_tablas_rds.py

Pide el endpoint y la clave al correr (no se guardan en ningún lado).
Se puede correr varias veces: no duplica nada.
"""

import getpass
import os
import sys

import psycopg

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "lambda_config"))
from esquema import SQL  # noqa: E402  (el mismo esquema que usa la Lambda)


def main():
    host = input("Endpoint de RDS (induplac-db.xxxx.us-east-1.rds.amazonaws.com): ").strip()
    clave = getpass.getpass("Clave de induplac_admin (no se ve al escribir): ")

    print("Conectando...")
    with psycopg.connect(host=host, port=5432, dbname="induplac", user="induplac_admin",
                         password=clave, sslmode="require", connect_timeout=10) as conn:
        conn.execute(SQL)
        conn.commit()
        print("Tablas creadas y datos cargados.\n")

        for tabla in ("locales", "dispositivos", "umbrales", "permisos_usuario"):
            n = conn.execute(f"SELECT count(*) FROM {tabla}").fetchone()[0]
            print(f"  {tabla:<18} {n} filas")

        print("\nUmbrales:")
        for fila in conn.execute("SELECT local_id, variable, advertencia, alerta, unidad FROM umbrales ORDER BY 1, 2"):
            print("  ", *fila)


if __name__ == "__main__":
    main()
