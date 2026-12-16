"""Comprueba que una nube recién levantada responde y tiene la historia de las dos sedes (tareas 69 y 70).

Uso: CLAVE_INGESTA=... comprobar_datos.py API_URL FECHA_DEL_RESPALDO(AAAA-MM-DD)
"""
import json
import os
import sys
import time
import urllib.request
from datetime import date, timedelta

api, fecha = sys.argv[1], date.fromisoformat(sys.argv[2])
desde, hasta = fecha - timedelta(days=6), fecha + timedelta(days=1)


def pedir(ruta):
    req = urllib.request.Request(api + ruta, headers={"x-induplac-key": os.environ["CLAVE_INGESTA"]})
    with urllib.request.urlopen(req, timeout=30) as r:
        return json.load(r)


for intento in range(6):
    try:
        pedir("/health")
        break
    except OSError as e:
        if intento == 5:
            sys.exit(f"La API no responde: {e}")
        time.sleep(5)
for local, nombre in (("local1", "Planta"), ("local2", "Oficinas")):
    r = pedir(f"/edge/historia?local_id={local}&desde={desde}T00:00:00Z&hasta={hasta}T00:00:00Z")
    print(f"  {nombre}: {len(r['intervalos'])} intervalos en la última semana del respaldo")
    if not r["intervalos"]:
        sys.exit(f"{nombre} no tiene datos restaurados.")
