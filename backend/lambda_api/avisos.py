"""Avisos en el celular (tareas 60 y 61): suscripciones Web Push y aviso de alertas nuevas.

- El dashboard (app instalada) pide permiso y manda su "suscripción" (endpoint + llaves del
  navegador) a POST /api/avisos. Se guarda en la tabla induplac-avisos con las sedes del usuario.
- Cuando se guarda una alerta NUEVA, esta Lambda le pide a induplac-avisos (Node.js, librería
  web-push) que la mande, sin esperar la respuesta: la ingesta nunca se frena por los avisos.
- La llave privada VAPID vive solo en la Lambda induplac-avisos, nunca aquí ni en el repo.
"""

import hashlib
import json
import os
from datetime import datetime, timedelta, timezone

FUNCION_AVISOS = os.environ.get("AVISOS_FUNCION", "")  # vacío = avisos apagados


def id_suscripcion(endpoint):
    """El endpoint es largo: la clave de la tabla es su hash (siempre el mismo para el mismo celular)."""
    return "sub#" + hashlib.sha256(endpoint.encode()).hexdigest()[:40]


def validar(cuerpo):
    """Devuelve la suscripción limpia o un texto de error."""
    sub = (cuerpo or {}).get("suscripcion") or {}
    endpoint = str(sub.get("endpoint", ""))
    llaves = sub.get("keys") or {}
    if not endpoint.startswith("https://") or len(endpoint) > 1000:
        return None, "Endpoint inválido."
    if not llaves.get("p256dh") or not llaves.get("auth"):
        return None, "Faltan las llaves del navegador."
    return {"endpoint": endpoint, "keys": {"p256dh": str(llaves["p256dh"]), "auth": str(llaves["auth"])}}, None


def item_suscripcion(sub, quien, ahora=None):
    """Registro de la tabla: a quién pertenece y de qué sedes recibe avisos."""
    return {
        "id": id_suscripcion(sub["endpoint"]),
        "tipo": "suscripcion",
        "suscripcion": json.dumps(sub),
        "usuario": quien["usuario"],
        "grupo": quien["grupo"],
        "locales": list(quien["locales"]),
        "creado": (ahora or datetime.now(timezone.utc)).isoformat(timespec="seconds"),
    }


def es_nueva(respuesta_update):
    """update_item con ReturnValues=UPDATED_OLD: sin atributos viejos = la alerta no existía."""
    return not (respuesta_update or {}).get("Attributes")


HORAS_RECIENTE = 2  # alertas más viejas (Edge que vuelve tras un corte largo, reenvío de historia) no avisan


def es_reciente(inicio_intervalo, ahora=None, horas=HORAS_RECIENTE):
    """Solo se avisa al celular de alertas de las últimas horas: si un Edge sube días atrasados
    (o reenvía su historia a una nube restaurada), no llega una lluvia de avisos viejos."""
    try:
        t = datetime.fromisoformat(str(inicio_intervalo).replace("Z", "+00:00"))
    except ValueError:
        return False
    if t.tzinfo is None:
        t = t.replace(tzinfo=timezone.utc)
    return (ahora or datetime.now(timezone.utc)) - t <= timedelta(hours=horas)


def pedir_envio(cliente_lambda, alerta):
    """Le pide a induplac-avisos que mande la alerta (asíncrono). Nunca lanza error."""
    if not FUNCION_AVISOS or not cliente_lambda:
        return False
    try:
        cliente_lambda.invoke(
            FunctionName=FUNCION_AVISOS,
            InvocationType="Event",
            Payload=json.dumps({"tipo": "alerta", "alerta": alerta}, default=str).encode(),
        )
        return True
    except Exception as e:  # el aviso es un extra: si falla, la alerta igual quedó guardada
        print("AVISO_NO_ENVIADO", repr(e))
        return False
