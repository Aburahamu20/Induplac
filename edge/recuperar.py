"""
Edge y nube se respaldan mutuamente (tarea 66).

1) Se rompió el Edge → el Edge NUEVO se restaura solo.
   Al arrancar, si su base no tiene intervalos de la sede y hay enlace con AWS, baja de la nube
   las últimas 4 semanas (+1 día) de intervalos y alertas. Así la regla de energía (promedio de
   4 semanas) y el dashboard de planta vuelven al tiro, y las horas hombre sin incidentes
   continúan desde el último valor en vez de partir de cero. No hay que correr nada a mano.

2) Se borró la nube → el Edge le devuelve su historia (comando a mano, una vez restaurada):
       python recuperar.py reenviar --desde 2026-11-01            (todas las sedes de este Edge)
       python recuperar.py reenviar --desde 2026-11-01 --local local1
   Sube los intervalos y alertas guardados en el Edge (nunca los borra) como carga histórica:
   la nube no recalcula alertas viejas ni manda avisos al celular por ellas.

Otros:  python recuperar.py restaurar [--forzar]   (lo mismo que hace solo al arrancar)
"""

import argparse
import logging
from datetime import datetime, timedelta, timezone
from urllib.parse import urlencode

import config
import db

log = logging.getLogger("recuperar")

DIAS_HISTORIA = 29   # 4 semanas para el promedio de energía + 1 día
VENTANA_DIAS = 7     # la API entrega máximo 8 días por llamada
LOTE = 50


def _iso(dt: datetime) -> str:
    return dt.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def ventanas(hasta: datetime, dias: int = DIAS_HISTORIA, paso: int = VENTANA_DIAS):
    """Tramos (desde, hasta) de a `paso` días que cubren los últimos `dias` días, del más antiguo al más nuevo."""
    inicio = hasta - timedelta(days=dias)
    while inicio < hasta:
        fin = min(inicio + timedelta(days=paso), hasta)
        yield _iso(inicio), _iso(fin)
        inicio = fin


# ---------- 1) Edge nuevo: bajar la historia de la nube ----------

def descargar_historia(pedir, local_id: str, ahora: datetime | None = None) -> dict:
    """Baja intervalos y alertas de la sede y continúa las horas hombre desde el último valor."""
    ahora = ahora or datetime.now(timezone.utc)
    total_i = total_a = 0
    ultimo = None
    for desde, hasta in ventanas(ahora):
        r = pedir("GET", "/edge/historia?" + urlencode({"local_id": local_id, "desde": desde, "hasta": hasta}))
        filas = r.get("intervalos") or []
        total_i += db.guardar_intervalos_de_la_nube(local_id, filas)
        total_a += db.guardar_alertas_de_la_nube(r.get("alertas") or [])
        if filas:
            ultimo = max(filas, key=lambda f: f["inicio_intervalo"])
    if ultimo and ultimo.get("hh_sin_incidentes") is not None and local_id in config.FECHA_INCIDENTE:
        # Las HH guardadas pasan a ser el último valor de la nube y las medidas vuelven a 0:
        # el contador continúa donde iba (no se reinicia ni se estima de nuevo).
        db.guardar_hh_historicas(local_id, config.FECHA_INCIDENTE[local_id], float(ultimo["hh_sin_incidentes"]),
                                 int(ahora.timestamp()))
        db.reiniciar_hh_medidas(local_id)
    return {"intervalos": total_i, "alertas": total_a}


class RestauradorInicial:
    """Lo llama el Edge en cada vuelta: si alguna sede tiene la base vacía y hay enlace, se restaura.
    Si falla (sin internet), lo intenta de nuevo en la vuelta siguiente; no frena al Edge."""

    def __init__(self, locales=None):
        self.pendientes = [l for l in (locales or config.LOCALES) if db.base_vacia(l)]
        if self.pendientes:
            log.info("Base sin historia para %s: se bajará de la nube apenas haya enlace.", ",".join(self.pendientes))

    def intentar(self, enlace) -> None:
        if not self.pendientes or enlace.estado == "offline" or not config.AWS_API_URL:
            return
        for local in list(self.pendientes):
            try:
                r = descargar_historia(enlace._pedir, local)
                log.info("%s: historia restaurada desde la nube (%d intervalos, %d alertas).",
                         local, r["intervalos"], r["alertas"])
                self.pendientes.remove(local)
            except Exception as e:  # se reintenta en la próxima vuelta
                log.warning("%s: no se pudo bajar la historia todavía (%s).", local, e)


# ---------- 2) Nube restaurada: el Edge le devuelve su historia ----------

def reenviar(pedir, local_id: str, desde: str) -> dict:
    """Sube como carga histórica todo lo que el Edge guarda desde `desde` (AAAA-MM-DD)."""
    filas = db.intervalos_desde(local_id, desde + "T00:00:00Z")
    alertas = [a for a in db.alertas(local_id) if a["inicio_intervalo"] >= desde]
    from sincronizacion import _alerta_para_nube
    enviados = 0
    for i in range(0, max(len(filas), 1), LOTE):
        lote = filas[i:i + LOTE]
        if not lote:
            break
        cuerpo = {
            "batch_id": f"{local_id}-reenvio-{lote[0]['inicio_intervalo']}",
            "local_id": local_id,
            "records": lote,
            "historico": True,  # la nube no recalcula alertas viejas ni avisa al celular por ellas
            "alertas": [_alerta_para_nube(a) for a in alertas] if i == 0 else [],
        }
        pedir("POST", "/intervalos", cuerpo)
        enviados += len(lote)
        log.info("%s: %d/%d intervalos reenviados", local_id, enviados, len(filas))
    return {"intervalos": enviados, "alertas": len(alertas) if filas else 0}


def main():
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
    ap = argparse.ArgumentParser(description="Recuperación Edge ↔ nube (tarea 66)")
    sub = ap.add_subparsers(dest="accion", required=True)
    r = sub.add_parser("reenviar", help="Subir la historia del Edge a una nube restaurada")
    r.add_argument("--desde", required=True, help="AAAA-MM-DD")
    r.add_argument("--local", help="local1 o local2 (por defecto, las sedes de este Edge)")
    s = sub.add_parser("restaurar", help="Bajar la historia de la nube (lo hace solo al arrancar)")
    s.add_argument("--forzar", action="store_true", help="Aunque la base ya tenga datos")
    a = ap.parse_args()

    if not config.AWS_API_URL or not config.CLAVE_INGESTA:
        raise SystemExit("Falta AWS_API_URL o CLAVE_INGESTA en edge/.env")
    from sincronizacion import Enlace
    pedir = Enlace()._pedir
    locales = [a.local] if getattr(a, "local", None) else config.LOCALES
    for local in locales:
        if a.accion == "reenviar":
            print(local, reenviar(pedir, local, a.desde))
        elif a.forzar or db.base_vacia(local):
            print(local, descargar_historia(pedir, local))
        else:
            print(local, "la base ya tiene historia; usa --forzar para bajarla igual")


if __name__ == "__main__":
    main()
