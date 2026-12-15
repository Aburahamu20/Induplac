"""Deja listo un dashboard ya compilado para una nube concreta, sin volver a compilar (tarea 70).

Uso: configurar_dashboard.py ORIGEN DESTINO API_URL CLIENT_ID REGION VAPID_PUBLICA
El kit lo compila con marcas (__INDUPLAC_...__) que aquí se reemplazan por los valores reales.
"""
import shutil
import sys
from pathlib import Path

MARCAS = ("__INDUPLAC_API_URL__", "__INDUPLAC_CLIENT_ID__", "__INDUPLAC_REGION__", "__INDUPLAC_VAPID__")


def configurar(origen, destino, valores):
    if any(not v or v == "None" for v in valores):
        sys.exit("Falta un valor de la nube (API, Cognito, región o llave de avisos).")
    shutil.rmtree(destino, ignore_errors=True)
    shutil.copytree(origen, destino)
    vistas = set()
    for f in Path(destino).rglob("*"):
        if f.suffix not in (".js", ".html", ".webmanifest"):
            continue
        t = f.read_text(encoding="utf-8")
        n = t
        for m, v in zip(MARCAS, valores):
            if m in n:
                vistas.add(m)
                n = n.replace(m, v)
        if n != t:
            f.write_text(n, encoding="utf-8")
    faltan = set(MARCAS) - vistas
    if faltan:
        sys.exit(f"El dashboard del kit no trae las marcas {sorted(faltan)}.")


if __name__ == "__main__":
    if len(sys.argv) != 7:
        sys.exit(__doc__)
    configurar(sys.argv[1], sys.argv[2], sys.argv[3:])
    print("Dashboard configurado.")
