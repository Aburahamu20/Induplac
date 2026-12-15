#!/usr/bin/env bash
# La nube de Induplac en us-west-2 (Oregon), como reserva de us-east-1. Se corre en CloudShell de us-east-1.
#   bash infra/otra_region.sh            crea la nube de reserva, carga el ultimo respaldo y mide el tiempo
#   bash infra/otra_region.sh activar    los 2 Edge empiezan a enviar a us-west-2 (simula que cayo us-east-1)
#   bash infra/otra_region.sh volver     los 2 Edge vuelven a us-east-1 y le reenvian lo de hoy
# La nube principal no se modifica. Sin RDS ni EC2 en us-west-2, casi no cuesta.
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
OTRA=us-west-2; PILA=induplac
paso()  { printf '\n\033[1;36m> %s\033[0m\n' "$*"; }
falla() { printf '\n\033[1;31mX %s\033[0m\n' "$*" >&2; exit 1; }
REPO="$HOME/Induplac"; PY="$HOME/venv-ansible/bin/python"; INV="$HOME/inventario-edge.ini"
R="$HOME/otra-region-resultados.txt"; CLAVES="$HOME/claves-temporales-us-west-2.txt"
[ -x "$PY" ] && [ -f "$HOME/induplac-secretos.env" ] || falla "Faltan archivos: corre primero infra/instalar_edges.sh."
salida() { aws cloudformation describe-stacks --region "$1" --stack-name "$PILA" \
  --query "Stacks[0].Outputs[?OutputKey=='$2'].OutputValue" --output text; }

# ---------------------------------------------------------------- activar / volver
if [ "${1:-}" = "activar" ] || [ "${1:-}" = "volver" ]; then
  if [ "$1" = activar ]; then DEST=$OTRA; else DEST=us-east-1; fi
  API=$(salida "$DEST" ApiUrl)
  curl -sSf "$API/health" >/dev/null || falla "La nube de $DEST no responde. No se cambio nada."
  paso "Los 2 Edge pasan a enviar a $DEST"
  T=$(date +%s); cd "$REPO/ansible"; AN="$HOME/venv-ansible/bin/ansible"
  "$AN" edge -i "$INV" -b -m ansible.builtin.lineinfile \
    -a "path=/opt/induplac/repo/edge/.env regexp=^AWS_API_URL= line=AWS_API_URL=$API"
  "$AN" edge -i "$INV" -b -m ansible.builtin.systemd_service -a "name=induplac-edge state=restarted"
  # La revision de "sede sin conexion" corre solo en la region activa, para no mandar avisos falsos
  if [ "$1" = activar ]; then
    aws events enable-rule --region $OTRA --name induplac-revisar-sedes
    aws events disable-rule --region us-east-1 --name induplac-revisar-sedes || echo "(us-east-1 no responde: se sigue)"
  else
    aws events disable-rule --region $OTRA --name induplac-revisar-sedes
    aws events enable-rule --region us-east-1 --name induplac-revisar-sedes
    sleep 15
    "$AN" edge -i "$INV" -b --become-user induplac -m ansible.builtin.shell \
      -a "cd /opt/induplac/repo/edge && /opt/induplac/venv/bin/python recuperar.py reenviar --desde $(date -u +%F)"
  fi
  echo "$(TZ=America/Santiago date '+%d/%m %H:%M') · $1: los Edge quedaron en $DEST en $(( $(date +%s) - T )) s" | tee -a "$R"
  echo "Dashboard de esa region: $(salida "$DEST" LinkApp)"
  if [ "$1" = activar ]; then echo "Para volver a la normalidad: bash infra/otra_region.sh volver"; fi
  exit 0
fi
[ -z "${1:-}" ] || falla "Opcion desconocida: $1 (usa activar o volver)."

# ---------------------------------------------------------------- crear la reserva
. "$HOME/induplac-secretos.env"
CUENTA=$(aws sts get-caller-identity --query Account --output text)
ORIGEN="induplac-codigo-$CUENTA"; CODIGO="induplac-codigo-$CUENTA-usw2"
BUCKET=$(aws cloudformation describe-stacks --region $OTRA --stack-name induplac-respaldo \
  --query "Stacks[0].Outputs[?OutputKey=='BucketRespaldo'].OutputValue" --output text)
VERSION=$(aws cloudformation describe-stacks --stack-name "$PILA" \
  --query "Stacks[0].Parameters[?ParameterKey=='CodigoVersion'].ParameterValue" --output text)

paso "1/6 Preparacion: respaldo reciente y codigo copiado a $OTRA"
ERR=$(aws lambda invoke --function-name induplac-respaldo --cli-read-timeout 310 /tmp/respaldo.json --query FunctionError --output text)
[ "$ERR" = "None" ] || falla "Fallo el respaldo: $(cat /tmp/respaldo.json)"
if ! aws s3api head-bucket --region $OTRA --bucket "$CODIGO" 2>/dev/null; then
  aws s3api create-bucket --region $OTRA --bucket "$CODIGO" --create-bucket-configuration LocationConstraint=$OTRA >/dev/null
  aws s3api put-public-access-block --region $OTRA --bucket "$CODIGO" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
fi
aws s3 cp --quiet --recursive --source-region us-east-1 --region $OTRA "s3://$ORIGEN/$VERSION/" "s3://$CODIGO/$VERSION/"
python3 - "$REPO/infra/plantilla.yaml" /tmp/plantilla-usw2.yaml <<'P'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
cambios = [
    ("BucketName: !Sub induplac-dashboard-${AWS::AccountId}\n", "BucketName: !Sub induplac-dashboard-${AWS::AccountId}-usw2\n"),
    ("      ScheduleExpression: rate(5 minutes)\n", "      ScheduleExpression: rate(5 minutes)\n      State: DISABLED\n"),
]
for a, b in cambios:
    if s.count(a) != 1:
        sys.exit("La plantilla cambio y no se pudo adaptar: " + a.strip())
    s = s.replace(a, b)
s = "".join(l for l in s.splitlines(True) if "UnusedAccountValidityDays" not in l)
open(sys.argv[2], "w", encoding="utf-8").write(s)
P

paso "2/6 Creando la nube en $OTRA (empieza a correr el tiempo)"
T0=$(date +%s)
aws cloudformation deploy --region $OTRA --stack-name "$PILA" --template-file /tmp/plantilla-usw2.yaml \
  --no-fail-on-empty-changeset --parameter-overrides CodigoBucket="$CODIGO" CodigoVersion="$VERSION" \
    ClaveIngesta="$CLAVE_INGESTA" VapidPublica="$VAPID_PUBLICA" VapidPrivada="$VAPID_PRIVADA" \
    BucketRespaldo="" ConRDS=no ConEdges=no \
  || { aws cloudformation describe-stack-events --region $OTRA --stack-name "$PILA" \
         --query 'StackEvents[?contains(ResourceStatus,`FAILED`)].[LogicalResourceId,ResourceStatusReason]' --output text | tail -n 5
       falla "No se creo la nube en $OTRA. La principal sigue igual. Manda captura."; }
T1=$(date +%s)

paso "3/6 Restaurando los datos y los usuarios desde el respaldo"
( umask 077; cd "$REPO/backend/scripts"; "$PY" restaurar_respaldo.py --bucket "$BUCKET" --region-destino $OTRA \
    --pool "$(salida $OTRA UserPoolId)" > "$CLAVES" 2>&1 ) || { grep -v '^    ' "$CLAVES"; falla "Fallo la restauracion."; }
grep -vE '^    ' "$CLAVES"
T2=$(date +%s)

paso "4/6 Publicando el dashboard de $OTRA"
rm -rf /tmp/dash; mkdir /tmp/dash
tar -C "$REPO/dashboard" --exclude=node_modules --exclude=dist --exclude=dist-planta --exclude='.env*.local' -cf - . | tar -C /tmp/dash -xf -
( cd /tmp/dash; export npm_config_cache=/tmp/npm-cache VITE_FUENTE=api VITE_AUTH=cognito VITE_DEMO=false VITE_COGNITO_REGION=$OTRA \
    VITE_API_URL="$(salida $OTRA ViteApiUrl)" VITE_COGNITO_CLIENT_ID="$(salida $OTRA ViteCognitoClientId)" VITE_VAPID_PUBLICA="$VAPID_PUBLICA"
  npm ci --no-audit --no-fund --silent && npm run build --silent >/tmp/build.log 2>&1 ) || { tail -n 20 /tmp/build.log; falla "No compilo el dashboard."; }
aws s3 sync --quiet --delete --region $OTRA /tmp/dash/dist "s3://$(salida $OTRA S3Bucket)"
T3=$(date +%s)

paso "5/6 Comprobando que la API de $OTRA responde con los datos"
API=$(salida $OTRA ApiUrl)
for _ in 1 2 3 4 5 6; do curl -sSf "$API/health" >/dev/null 2>&1 && break; sleep 5; done
CLAVE_INGESTA="$CLAVE_INGESTA" python3 - "$API" <<'P'
import json, os, sys, urllib.request
from datetime import datetime, timedelta, timezone
h = datetime.now(timezone.utc); f = "%Y-%m-%dT%H:%M:%SZ"
for l, n in (("local1", "Planta"), ("local2", "Oficinas")):
    u = f"{sys.argv[1]}/edge/historia?local_id={l}&desde={(h - timedelta(days=7)).strftime(f)}&hasta={h.strftime(f)}"
    r = json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"x-induplac-key": os.environ["CLAVE_INGESTA"]}), timeout=30))
    print(f"  {n}: {len(r['intervalos'])} intervalos de los ultimos 7 dias")
    if not r["intervalos"]:
        sys.exit("No hay datos restaurados.")
P
T4=$(date +%s)

paso "6/6 Listo"
{ echo "NUBE EN $OTRA · $(TZ=America/Santiago date '+%d/%m/%Y %H:%M')"
  echo "  Crear la nube:              $((T1 - T0)) s"
  echo "  Restaurar datos y usuarios: $((T2 - T1)) s"
  echo "  Publicar el dashboard:      $((T3 - T2)) s"
  echo "  Comprobar:                  $((T4 - T3)) s"
  echo "  TOTAL: $(( (T4 - T0) / 60 )) min $(( (T4 - T0) % 60 )) s"; } | tee -a "$R"
echo; echo "Dashboard de $OTRA: $(salida $OTRA LinkApp)"
echo "Claves temporales de los usuarios (privado, no mandar captura): cat $CLAVES"
