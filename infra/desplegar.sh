#!/usr/bin/env bash
# Crea (o actualiza) TODA la nube de Induplac en un Learner Lab, con CloudFormation (tarea 68).
# Se corre en AWS CloudShell (us-east-1), desde la raíz del repo:
#
#   git clone https://github.com/Aburahamu20/Induplac.git && cd Induplac
#   bash infra/desplegar.sh
#
# Opciones (variables de entorno antes del comando):
#   CON_RDS=si        crea también RDS + induplac-config (cobra por hora: apagarlo después)
#   CON_EDGES=si      crea las 2 EC2 que simulan las Raspberry Pi (luego: infra/instalar_edges.sh).
#                     Si ya existen se conservan; para borrarlas hay que pedirlo: CON_EDGES=no
#   IP_SSH=1.2.3.4/32 desde dónde se permite SSH a los Edge (por defecto 0.0.0.0/0)
#   SIN_RESPALDO=si   no crea el bucket de respaldo en us-west-2
#   PAQUETES=carpeta  usa las Lambdas ya empaquetadas del kit, sin npm ni PyPI (lo usa RECUPERAR.sh)
#   VAPID_PUBLICA=... VAPID_PRIVADA=...   reusar las llaves de avisos de antes (si se tienen)
#
# Los secretos (clave del Edge, llaves VAPID, clave de RDS) se generan solos la primera vez y se
# guardan en ~/induplac-secretos.env (solo tu usuario lo puede leer). No se muestran en pantalla.
# Se puede correr las veces que se quiera: si nada cambió, no cambia nada.
set -euo pipefail

REGION=us-east-1
REGION_RESPALDO=us-west-2
PILA=induplac
PILA_RESPALDO=induplac-respaldo
SECRETOS="$HOME/induplac-secretos.env"
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
TRABAJO="$(mktemp -d)"
trap 'rm -rf "$TRABAJO"' EXIT
INICIO=$(date +%s)

paso() { printf '\n\033[1;36m▶ %s\033[0m\n' "$*"; }
falla() { printf '\n\033[1;31m✖ %s\033[0m\n' "$*" >&2; exit 1; }

command -v aws >/dev/null || falla "Falta la AWS CLI (¿estás en CloudShell?)."
[ -n "${PAQUETES:-}" ] || command -v npm >/dev/null || falla "Falta Node.js/npm (CloudShell lo trae)."
CUENTA=$(aws sts get-caller-identity --query Account --output text) || falla "Sin credenciales: abre CloudShell desde la consola del lab."
VERSION=${VERSION_CODIGO:-$(git -C "$RAIZ" rev-parse --short HEAD 2>/dev/null || date +%Y%m%d%H%M%S)}
echo "Cuenta $CUENTA · región $REGION · versión del código $VERSION"

# Si la pila ya tiene los Edge, se conservan aunque se olvide CON_EDGES=si (al apagar RDS se borraban)
TENIA=$(aws cloudformation describe-stacks --region "$REGION" --stack-name "$PILA" \
  --query "Stacks[0].Parameters[?ParameterKey=='ConEdges'].ParameterValue" --output text 2>/dev/null || true)
if [ "$TENIA" = "si" ] && [ -z "${CON_EDGES:-}" ]; then
  CON_EDGES=si; echo "Los 2 Edge ya existen: se conservan (para borrarlos: CON_EDGES=no)."
fi
# Si Ubuntu publico una imagen nueva, CloudFormation reemplazaria las EC2 (y se perderia su base)
if [ "$TENIA" = "si" ] && [ "${CON_EDGES:-}" = "si" ] && [ "${REEMPLAZAR_EDGES:-no}" != "si" ]; then
  NUEVA=$(aws ssm get-parameter --region "$REGION" --query Parameter.Value --output text \
    --name /aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id)
  ACTUAL=$(aws ec2 describe-instances --region "$REGION" --filters Name=tag:Name,Values=edge-planta \
    Name=instance-state-name,Values=pending,running,stopping,stopped --query 'Reservations[0].Instances[0].ImageId' --output text)
  [ "$ACTUAL" = "None" ] || [ "$ACTUAL" = "$NUEVA" ] || falla "Hay una imagen nueva de Ubuntu: seguir reemplazaria los 2 Edge. Respaldalos (infra/respaldo_edges.sh) y usa REEMPLAZAR_EDGES=si."
fi

# ---------------------------------------------------------------- 1. Secretos
paso "1/7 Secretos (se guardan en $SECRETOS, no se muestran)"
umask 077
[ -f "$SECRETOS" ] && . "$SECRETOS"
CLAVE_INGESTA=${CLAVE_INGESTA:-$(openssl rand -hex 32)}
CLAVE_BD=${CLAVE_BD:-$(openssl rand -hex 20)}
if [ -z "${VAPID_PUBLICA:-}" ] || [ -z "${VAPID_PRIVADA:-}" ]; then
  echo "Generando llaves VAPID nuevas para los avisos..."
  if [ -n "${PAQUETES:-}" ]; then  # la librería ya viene dentro de la Lambda de avisos
    unzip -q "$PAQUETES/induplac-avisos.zip" 'node_modules/*' -d "$TRABAJO/llaves"
    LLAVES=$(cd "$TRABAJO/llaves" && node -e 'console.log(JSON.stringify(require("web-push").generateVAPIDKeys()))')
  else
    LLAVES=$(cd "$TRABAJO" && npx --yes web-push@4.0.0 generate-vapid-keys --json)
  fi
  VAPID_PUBLICA=$(echo "$LLAVES" | python3 -c 'import json,sys; print(json.load(sys.stdin)["publicKey"])')
  VAPID_PRIVADA=$(echo "$LLAVES" | python3 -c 'import json,sys; print(json.load(sys.stdin)["privateKey"])')
fi
cat > "$SECRETOS" <<EOF
# Secretos de Induplac (cuenta $CUENTA). NO subir al repo ni pegar en el chat o el grupo.
CLAVE_INGESTA=$CLAVE_INGESTA
CLAVE_BD=$CLAVE_BD
VAPID_PUBLICA=$VAPID_PUBLICA
VAPID_PRIVADA=$VAPID_PRIVADA
EOF
chmod 600 "$SECRETOS"
umask 022

# ---------------------------------------------------------------- 2. Paquetes de las Lambdas
paso "2/7 Empaquetando las Lambdas"
if [ -n "${PAQUETES:-}" ]; then
for f in api avisos respaldo config; do
  cp "$PAQUETES/induplac-$f.zip" "$TRABAJO/" || falla "Falta induplac-$f.zip en $PAQUETES."
done
echo "Usando las Lambdas ya empaquetadas del kit."
else
B="$RAIZ/backend"
(cd "$B/lambda_api" && zip -q "$TRABAJO/induplac-api.zip" lambda_function.py auditoria.py usuarios.py umbrales.py permisos.py avisos.py)
(cd "$B/lambda_respaldo" && zip -q "$TRABAJO/induplac-respaldo.zip" lambda_function.py)
(cd "$B/lambda_avisos" && npm ci --omit=dev --silent && zip -qr "$TRABAJO/induplac-avisos.zip" index.mjs logica.mjs package.json node_modules)
mkdir -p "$TRABAJO/config"
pip3 install --quiet --target "$TRABAJO/config" -r "$B/lambda_config/requirements.txt"
cp "$B/lambda_config/lambda_function.py" "$B/lambda_config/esquema.py" "$TRABAJO/config/"
cp "$B/lambda_api/auditoria.py" "$B/lambda_api/permisos.py" "$B/lambda_api/umbrales.py" "$TRABAJO/config/"
curl -sSfo "$TRABAJO/config/global-bundle.pem" https://truststore.pki.rds.amazonaws.com/global/global-bundle.pem
(cd "$TRABAJO/config" && zip -qr "$TRABAJO/induplac-config.zip" .)
fi

CODIGO="induplac-codigo-$CUENTA"
if ! aws s3api head-bucket --bucket "$CODIGO" 2>/dev/null; then
  aws s3api create-bucket --bucket "$CODIGO" --region "$REGION" >/dev/null
  aws s3api put-public-access-block --bucket "$CODIGO" --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
fi
for f in api avisos respaldo config; do
  aws s3 cp --quiet "$TRABAJO/induplac-$f.zip" "s3://$CODIGO/$VERSION/induplac-$f.zip"
done
echo "Código en s3://$CODIGO/$VERSION/"

# ---------------------------------------------------------------- 3. Respaldo en us-west-2
BUCKET_RESPALDO=""
if [ "${SIN_RESPALDO:-no}" != "si" ]; then
  paso "3/7 Bucket de respaldo en $REGION_RESPALDO"
  aws cloudformation deploy --region "$REGION_RESPALDO" --stack-name "$PILA_RESPALDO" \
    --template-file "$RAIZ/infra/respaldo-us-west-2.yaml" --no-fail-on-empty-changeset
  BUCKET_RESPALDO=$(aws cloudformation describe-stacks --region "$REGION_RESPALDO" --stack-name "$PILA_RESPALDO" \
    --query "Stacks[0].Outputs[?OutputKey=='BucketRespaldo'].OutputValue" --output text)
else
  paso "3/7 Respaldo: omitido (SIN_RESPALDO=si)"
fi

# ---------------------------------------------------------------- 4. Red (solo con RDS)
VPC=""; SUBREDES=""; RUTAS=""
if [ "${CON_RDS:-no}" = "si" ]; then
  paso "4/7 Buscando la VPC por defecto (para RDS)"
  VPC=$(aws ec2 describe-vpcs --region "$REGION" --filters Name=isDefault,Values=true --query "Vpcs[0].VpcId" --output text)
  [ "$VPC" != "None" ] || falla "No hay VPC por defecto en $REGION."
  SUBREDES=$(aws ec2 describe-subnets --region "$REGION" --filters Name=vpc-id,Values="$VPC" Name=default-for-az,Values=true \
    --query "Subnets[?AvailabilityZoneId!='use1-az3'].SubnetId" --output text | tr '\t' ',')
  RUTAS=$(aws ec2 describe-route-tables --region "$REGION" --filters Name=vpc-id,Values="$VPC" Name=association.main,Values=true \
    --query "RouteTables[0].RouteTableId" --output text)
  echo "VPC $VPC · subredes $SUBREDES · rutas $RUTAS"
else
  paso "4/7 RDS: omitido (para crearlo: CON_RDS=si)"
fi

# ---------------------------------------------------------------- 5. La nube
paso "5/7 Creando la nube con CloudFormation (pila '$PILA', toma ~5 min; con RDS ~15)"
aws cloudformation deploy --region "$REGION" --stack-name "$PILA" \
  --template-file "$RAIZ/infra/plantilla.yaml" --no-fail-on-empty-changeset \
  --parameter-overrides \
    CodigoBucket="$CODIGO" CodigoVersion="$VERSION" \
    ClaveIngesta="$CLAVE_INGESTA" VapidPublica="$VAPID_PUBLICA" VapidPrivada="$VAPID_PRIVADA" \
    BucketRespaldo="$BUCKET_RESPALDO" \
    ConRDS="${CON_RDS:-no}" ClaveBD="$CLAVE_BD" VpcId="$VPC" Subredes="$SUBREDES" TablaRutas="$RUTAS" \
    ConEdges="${CON_EDGES:-no}" IpSsh="${IP_SSH:-0.0.0.0/0}" \
  || falla "Falló la pila. Mira el motivo en CloudFormation → $PILA → Events (el primer CREATE_FAILED)."

salida() { aws cloudformation describe-stacks --region "$REGION" --stack-name "$PILA" \
  --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text; }
API=$(salida ApiUrl)

# ---------------------------------------------------------------- 6. Datos iniciales
paso "6/7 Revisando la API y cargando la configuración"
# La auditoría no se puede borrar (tarea 27). Va aquí y no en la plantilla: ver el comentario allá.
aws dynamodb update-table --region "$REGION" --table-name induplac-auditoria \
  --deletion-protection-enabled >/dev/null 2>&1 || true
for i in 1 2 3 4 5 6; do curl -sSf "$API/health" >/dev/null 2>&1 && break; sleep 5; done
curl -sSf "$API/health" && echo
if [ "${CON_RDS:-no}" = "si" ]; then
  aws lambda wait function-active-v2 --region "$REGION" --function-name induplac-config
  aws lambda invoke --region "$REGION" --function-name induplac-config \
    --cli-binary-format raw-in-base64-out --payload '{"accion":"inicializar_bd"}' "$TRABAJO/bd.json" >/dev/null
  echo "RDS: $(cat "$TRABAJO/bd.json")"
fi
if [ -n "$BUCKET_RESPALDO" ]; then
  aws lambda invoke --region "$REGION" --function-name induplac-respaldo "$TRABAJO/resp.json" >/dev/null \
    && echo "Primer respaldo hecho en s3://$BUCKET_RESPALDO/respaldos/"
fi

# ---------------------------------------------------------------- 7. Resumen
FIN=$(( $(date +%s) - INICIO ))
paso "7/7 Listo en $((FIN / 60)) min $((FIN % 60)) s — anota este tiempo para la defensa"
cat <<EOF

GitHub → Settings → Secrets and variables → Actions → Variables (reemplazar las 4):
  VITE_API_URL            $(salida ViteApiUrl)
  VITE_COGNITO_CLIENT_ID  $(salida ViteCognitoClientId)
  S3_BUCKET               $(salida S3Bucket)
  VITE_VAPID_PUBLICA      $VAPID_PUBLICA
Y en Secrets: AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY y AWS_SESSION_TOKEN de este lab.
Después: Actions → Deploy → que = todo.

User pool:    $(salida UserPoolId)
API (Edge):   $API
App:          $(salida LinkApp)
Instalar:     $(salida LinkInstalar)
EOF
if [ "${CON_EDGES:-no}" = "si" ]; then
  echo "Edge planta:   $(salida IpEdgePlanta)"
  echo "Edge oficinas: $(salida IpEdgeOficinas)"
fi
cat <<EOF

Primer usuario (admin general; Cognito le manda la clave temporal por correo):
  bash infra/crear_usuario.sh <usuario> <correo> admin-general todas

Secretos (clave del Edge, llaves VAPID, clave de RDS): cat $SECRETOS
  → cópialos a un lugar privado. Si se pierde la cuenta, se pierde también este archivo.
EOF
