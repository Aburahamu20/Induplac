"""
Restaura la nube de Induplac desde el respaldo diario en us-west-2 (tarea 65).

Se usa si se borra AWS (la cuenta, la región o el Learner Lab) y para el SIMULACRO:
restaurar en us-west-2 y medir cuánto tarda en volver (RTO).

Qué hace:
  1. Busca el respaldo más reciente (o el de --fecha) en el bucket.
  2. Crea cada tabla DynamoDB que falte, con las mismas llaves, y carga sus datos.
  3. (Opcional, --pool) vuelve a crear los usuarios de Cognito con sus grupos y sede.
     Cognito no permite exportar contraseñas: cada usuario recibe una clave temporal
     (se muestra al final) y la cambia en su primer login, igual que una cuenta nueva.
Al final muestra cuánto tardó cada parte.

Requisitos (en el PC): Python 3 + boto3 (pip install boto3) y las credenciales del lab
(AWS Details → AWS CLI → pegarlas en ~/.aws/credentials o como variables de entorno).

Uso (PowerShell, desde backend/scripts):
    # Ver qué hay, sin cambiar nada:
    python restaurar_respaldo.py --bucket NOMBRE --region-destino us-west-2 --revisar
    # Simulacro: restaurar en us-west-2 con otro nombre para no pisar nada:
    python restaurar_respaldo.py --bucket NOMBRE --region-destino us-west-2 --sufijo simulacro
    # Recuperación real (nube nueva en us-east-1), con usuarios:
    python restaurar_respaldo.py --bucket NOMBRE --region-destino us-east-1 --pool us-east-1_XXXX
"""

import argparse
import gzip
import json
import secrets
import string
import sys
import time

LOTE = 25  # máximo de batch_write_item en DynamoDB


def lotes(items, n=LOTE):
    for i in range(0, len(items), n):
        yield items[i:i + n]


def leer_lineas(datos_gzip):
    texto = gzip.decompress(datos_gzip).decode("utf-8")
    return [json.loads(l) for l in texto.splitlines() if l.strip()]


def fecha_mas_reciente(prefijos):
    """De ['respaldos/2026-12-11/', 'respaldos/2026-12-12/'] → '2026-12-12'."""
    fechas = sorted(p.rstrip("/").split("/")[-1] for p in prefijos)
    return fechas[-1] if fechas else None


def esquema_destino(esquema, sufijo):
    e = dict(esquema)
    e["TableName"] = f"{esquema['TableName']}-{sufijo}" if sufijo else esquema["TableName"]
    return e


def clave_temporal():
    """Cumple la política por defecto de Cognito: mayúscula, minúscula, número y símbolo."""
    base = [secrets.choice(string.ascii_uppercase), secrets.choice(string.ascii_lowercase),
            secrets.choice(string.digits), secrets.choice("!#%*+-=?")]
    base += [secrets.choice(string.ascii_letters + string.digits) for _ in range(10)]
    secrets.SystemRandom().shuffle(base)
    return "".join(base)


def cargar_tabla(dynamo, nombre, items):
    for lote in lotes(items):
        pendientes = {nombre: [{"PutRequest": {"Item": it}} for it in lote]}
        espera = 0.2
        while pendientes:
            r = dynamo.batch_write_item(RequestItems=pendientes)
            pendientes = r.get("UnprocessedItems") or {}
            if pendientes:  # DynamoDB pide ir más lento: se reintenta lo que faltó
                time.sleep(espera)
                espera = min(espera * 2, 5)


def crear_si_falta(dynamo, esquema):
    nombre = esquema["TableName"]
    try:
        dynamo.describe_table(TableName=nombre)
        return False
    except dynamo.exceptions.ResourceNotFoundException:
        dynamo.create_table(**esquema)
        dynamo.get_waiter("table_exists").wait(TableName=nombre)
        return True


def restaurar_usuarios(cognito, pool, usuarios):
    creados = []
    existentes = {g["GroupName"] for g in cognito.list_groups(UserPoolId=pool, Limit=60).get("Groups", [])}
    for u in usuarios:
        attrs = []
        if u.get("correo"):
            attrs += [{"Name": "email", "Value": u["correo"]}, {"Name": "email_verified", "Value": "true"}]
        if u.get("sede"):
            attrs.append({"Name": "custom:sede", "Value": u["sede"]})
        clave = clave_temporal()
        try:
            cognito.admin_create_user(UserPoolId=pool, Username=u["usuario"], UserAttributes=attrs,
                                      TemporaryPassword=clave, MessageAction="SUPPRESS")
        except cognito.exceptions.UsernameExistsException:
            print(f"  · {u['usuario']}: ya existía, se deja igual")
            continue
        for g in u.get("grupos", []):
            if g not in existentes:
                cognito.create_group(UserPoolId=pool, GroupName=g)
                existentes.add(g)
            cognito.admin_add_user_to_group(UserPoolId=pool, Username=u["usuario"], GroupName=g)
        if not u.get("activo", True):
            cognito.admin_disable_user(UserPoolId=pool, Username=u["usuario"])
        creados.append((u["usuario"], clave))
    return creados


def main():
    import boto3  # aquí, para que las pruebas no lo necesiten

    ap = argparse.ArgumentParser(description="Restaurar Induplac desde el respaldo en us-west-2")
    ap.add_argument("--bucket", required=True, help="Bucket del respaldo (BUCKET_RESPALDO)")
    ap.add_argument("--region-respaldo", default="us-west-2")
    ap.add_argument("--region-destino", required=True, help="Dónde crear las tablas (us-west-2 o us-east-1)")
    ap.add_argument("--fecha", help="AAAA-MM-DD (por defecto, la más reciente)")
    ap.add_argument("--sufijo", default="", help="Se agrega al nombre de cada tabla (ej. simulacro → induplac-intervalos-simulacro)")
    ap.add_argument("--pool", help="User pool de Cognito donde recrear los usuarios (opcional)")
    ap.add_argument("--revisar", action="store_true", help="Solo mostrar qué hay, sin cambiar nada")
    a = ap.parse_args()

    t0 = time.time()
    s3 = boto3.client("s3", region_name=a.region_respaldo)
    if not a.fecha:
        r = s3.list_objects_v2(Bucket=a.bucket, Prefix="respaldos/", Delimiter="/")
        a.fecha = fecha_mas_reciente([p["Prefix"] for p in r.get("CommonPrefixes", [])])
        if not a.fecha:
            sys.exit("No hay respaldos en el bucket.")
    base = f"respaldos/{a.fecha}/"
    manifiesto = json.loads(s3.get_object(Bucket=a.bucket, Key=base + "manifiesto.json")["Body"].read())
    print(f"Respaldo del {manifiesto['creado']} (origen {manifiesto['region_origen']})")
    for t in manifiesto["tablas"]:
        print(f"  {t['tabla']}: {t['registros']} registros")
    if manifiesto.get("errores"):
        print("  Avisos del respaldo:", *manifiesto["errores"], sep="\n   - ")
    if a.revisar:
        return

    dynamo = boto3.client("dynamodb", region_name=a.region_destino)
    tiempos = {}
    for t in manifiesto["tablas"]:
        inicio = time.time()
        esquema = esquema_destino(t["esquema"], a.sufijo)
        nueva = crear_si_falta(dynamo, esquema)
        items = leer_lineas(s3.get_object(Bucket=a.bucket, Key=t["objeto"])["Body"].read())
        cargar_tabla(dynamo, esquema["TableName"], items)
        tiempos[esquema["TableName"]] = time.time() - inicio
        print(f"✓ {esquema['TableName']}: {len(items)} registros ({'creada' if nueva else 'ya existía'}), "
              f"{tiempos[esquema['TableName']]:.1f} s")

    if a.pool:
        usuarios = json.loads(s3.get_object(Bucket=a.bucket, Key=base + "usuarios-cognito.json")["Body"].read())
        creados = restaurar_usuarios(boto3.client("cognito-idp", region_name=a.region_destino), a.pool, usuarios)
        print(f"✓ Usuarios de Cognito: {len(creados)} creados. Claves TEMPORALES (cada uno la cambia al entrar):")
        for usuario, clave in creados:
            print(f"    {usuario:<28} {clave}")
        print("  Entrégalas por un canal privado y no las guardes en el repo.")

    print(f"\nTOTAL: {time.time() - t0:.1f} s para los datos (sin contar crear Lambdas y API).")


if __name__ == "__main__":
    main()
