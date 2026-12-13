"""
Lambda induplac-respaldo (tarea 65): copia diaria de la nube a OTRA región (us-west-2).

Estrategia "respaldo y restauración" (backup & restore): no se duplica la nube en otra
región (caro), pero todos los días queda una copia allá para reconstruirla si se borra la
cuenta, la región o el Learner Lab. La restauración la hace backend/scripts/restaurar_respaldo.py.

Qué copia:
  - Cada tabla DynamoDB (datos + cómo crearla de nuevo: llaves e índices)
  - Los usuarios de Cognito (nombre, correo, sede y grupo; las contraseñas NO se pueden exportar)
Dónde: s3://BUCKET_RESPALDO/respaldos/AAAA-MM-DD/  (un .jsonl.gz por tabla + manifiesto.json)
Además, revisa que cada tabla tenga PITR (recuperación a cualquier momento de 35 días) y lo activa.

Variables de entorno:
  BUCKET_RESPALDO   bucket S3 creado en la región de respaldo (obligatorio)
  REGION_RESPALDO   (por defecto us-west-2)
  TABLAS            (por defecto las 5 tablas de Induplac, separadas por coma)
  USER_POOL_ID      user pool de Cognito (vacío = no respalda usuarios)
Se dispara con EventBridge una vez al día. Solo usa boto3 (viene en Lambda).
"""

import gzip
import io
import json
import os
import time
from datetime import datetime, timezone

import boto3

TABLAS_INDUPLAC = "induplac-intervalos,induplac-alertas,induplac-auditoria,induplac-umbrales,induplac-avisos"


def esquema_para_crear(descripcion):
    """De describe_table saca solo lo necesario para volver a crear la tabla vacía."""
    t = descripcion["Table"]
    esquema = {
        "TableName": t["TableName"],
        "KeySchema": t["KeySchema"],
        "AttributeDefinitions": t["AttributeDefinitions"],
        "BillingMode": "PAY_PER_REQUEST",
    }
    indices = [
        {"IndexName": i["IndexName"], "KeySchema": i["KeySchema"], "Projection": i["Projection"]}
        for i in t.get("GlobalSecondaryIndexes", [])
    ]
    if indices:
        esquema["GlobalSecondaryIndexes"] = indices
    return esquema


def carpeta(fecha):
    return f"respaldos/{fecha:%Y-%m-%d}/"


def comprimir_lineas(items):
    """Items en formato DynamoDB (con tipos: {"S": ...}, {"N": ...}) → JSON por línea, en gzip."""
    buf = io.BytesIO()
    with gzip.GzipFile(fileobj=buf, mode="wb") as gz:
        for it in items:
            gz.write((json.dumps(it, ensure_ascii=False) + "\n").encode("utf-8"))
    return buf.getvalue()


def usuario_resumido(u, grupos):
    """Lo que hace falta para volver a crear el usuario (sin contraseña: Cognito no la entrega)."""
    attrs = {a["Name"]: a["Value"] for a in u.get("Attributes", [])}
    return {
        "usuario": u["Username"],
        "correo": attrs.get("email"),
        "sede": attrs.get("custom:sede"),
        "grupos": grupos,
        "activo": u.get("Enabled", True),
    }


def respaldar_tabla(dynamo, s3, bucket, dir_fecha, tabla):
    inicio = time.time()
    esquema = esquema_para_crear(dynamo.describe_table(TableName=tabla))
    items = []
    for pagina in dynamo.get_paginator("scan").paginate(TableName=tabla):
        items.extend(pagina.get("Items", []))
    datos = comprimir_lineas(items)
    clave = f"{dir_fecha}{tabla}.jsonl.gz"
    s3.put_object(Bucket=bucket, Key=clave, Body=datos, ContentType="application/gzip")
    return {"tabla": tabla, "objeto": clave, "registros": len(items), "bytes": len(datos),
            "segundos": round(time.time() - inicio, 2), "esquema": esquema}


def asegurar_pitr(dynamo, tabla):
    """Activa la recuperación a un punto en el tiempo (35 días) si estaba apagada."""
    try:
        r = dynamo.describe_continuous_backups(TableName=tabla)
        estado = r["ContinuousBackupsDescription"]["PointInTimeRecoveryDescription"]["PointInTimeRecoveryStatus"]
        if estado != "ENABLED":
            dynamo.update_continuous_backups(
                TableName=tabla, PointInTimeRecoverySpecification={"PointInTimeRecoveryEnabled": True})
            return "activado ahora"
        return "ya estaba"
    except Exception as e:  # sin permiso en el lab: se informa, el respaldo sigue igual
        return f"no se pudo ({type(e).__name__})"


def respaldar_usuarios(cognito, pool):
    salida, args = [], {"UserPoolId": pool, "Limit": 60}
    while True:
        r = cognito.list_users(**args)
        for u in r.get("Users", []):
            g = cognito.admin_list_groups_for_user(UserPoolId=pool, Username=u["Username"])
            salida.append(usuario_resumido(u, [x["GroupName"] for x in g.get("Groups", [])]))
        if not r.get("PaginationToken"):
            return salida
        args["PaginationToken"] = r["PaginationToken"]


def lambda_handler(_evento, _contexto):
    bucket = os.environ["BUCKET_RESPALDO"]
    region = os.environ.get("REGION_RESPALDO", "us-west-2")
    tablas = [t.strip() for t in os.environ.get("TABLAS", TABLAS_INDUPLAC).split(",") if t.strip()]
    pool = os.environ.get("USER_POOL_ID", "")
    ahora = datetime.now(timezone.utc)
    dir_fecha = carpeta(ahora)

    dynamo = boto3.client("dynamodb")             # tablas en la región principal (us-east-1)
    s3 = boto3.client("s3", region_name=region)   # el respaldo queda en la OTRA región

    manifiesto = {"creado": ahora.isoformat(timespec="seconds"), "region_origen": dynamo.meta.region_name,
                  "region_respaldo": region, "tablas": [], "pitr": {}, "errores": []}
    for t in tablas:
        try:
            manifiesto["tablas"].append(respaldar_tabla(dynamo, s3, bucket, dir_fecha, t))
            manifiesto["pitr"][t] = asegurar_pitr(dynamo, t)
        except Exception as e:  # una tabla que no existe no debe frenar las demás
            manifiesto["errores"].append(f"{t}: {type(e).__name__}: {e}")
    if pool:
        try:
            usuarios = respaldar_usuarios(boto3.client("cognito-idp"), pool)
            s3.put_object(Bucket=bucket, Key=f"{dir_fecha}usuarios-cognito.json",
                          Body=json.dumps(usuarios, ensure_ascii=False, indent=1).encode("utf-8"),
                          ContentType="application/json")
            manifiesto["usuarios_cognito"] = len(usuarios)
        except Exception as e:
            manifiesto["errores"].append(f"cognito: {type(e).__name__}: {e}")

    s3.put_object(Bucket=bucket, Key=f"{dir_fecha}manifiesto.json",
                  Body=json.dumps(manifiesto, ensure_ascii=False, indent=1).encode("utf-8"),
                  ContentType="application/json")
    resumen = {t["tabla"]: t["registros"] for t in manifiesto["tablas"]}
    print("RESPALDO", dir_fecha, json.dumps(resumen), "errores:", len(manifiesto["errores"]))
    return {"carpeta": dir_fecha, "registros": resumen, "pitr": manifiesto["pitr"], "errores": manifiesto["errores"]}
