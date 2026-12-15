#!/usr/bin/env bash
# Reconstruye la nube de Induplac en una cuenta de AWS VACIA, solo con este kit: sin GitHub, npm ni PyPI.
# Se corre en CloudShell (us-east-1), dentro de la carpeta del kit:
#   bash RECUPERAR.sh                  la nube, los datos, los usuarios y el dashboard
#   CON_EDGES=si bash RECUPERAR.sh     ademas crea las 2 EC2 que hacen de Raspberry Pi
# Para conservar las claves de antes: crear primero ~/induplac-secretos.env. Si no, se generan nuevas.
# Si ya hay una nube de Induplac en la cuenta, se detiene sin cambiar nada.
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
paso()  { printf '\n\033[1;36m> %s\033[0m\n' "$*"; }
falla() { printf '\n\033[1;31mX %s\033[0m\n' "$*" >&2; exit 1; }
K="$(cd "$(dirname "$0")" && pwd)"; REPO="$HOME/Induplac"; VENV="$HOME/venv-recuperar"
MARCA="$HOME/.induplac-recuperando"; CLAVES="$HOME/claves-temporales.txt"; T0=$(date +%s)
[ -f "$K/SHA256SUMS" ] || falla "Corre este archivo dentro de la carpeta del kit."
FECHA=$(cat "$K/datos/fecha.txt")

paso "1/6 Revisando el kit y la cuenta"
( cd "$K" && sha256sum --quiet -c SHA256SUMS ) || falla "El kit esta danado o alguien lo cambio."
CUENTA=$(aws sts get-caller-identity --query Account --output text) || falla "Sin credenciales: abre CloudShell desde la consola."
if [ "$(cat "$MARCA" 2>/dev/null || true)" != "$CUENTA" ]; then
  if aws cloudformation describe-stacks --stack-name induplac >/dev/null 2>&1; then
    falla "En la cuenta $CUENTA ya hay una nube de Induplac. No se toco nada."
  fi
  [ ! -e "$REPO" ] || falla "Ya existe ~/Induplac. Cambiale el nombre antes: mv ~/Induplac ~/Induplac-anterior"
  echo "$CUENTA" > "$MARCA"
fi
tar -xzf "$K/codigo/induplac-codigo.tar.gz" -C "$HOME"
echo "Kit del $FECHA, version $(cut -c1-7 "$K/codigo/version.txt"), cuenta $CUENTA"

paso "2/6 Creando la nube"
PAQUETES="$K/lambdas" VERSION_CODIGO="kit-$(cut -c1-7 "$K/codigo/version.txt")" bash "$REPO/infra/desplegar.sh"
. "$HOME/induplac-secretos.env"
salida() { aws cloudformation describe-stacks --stack-name induplac --query "Stacks[0].Outputs[?OutputKey=='$1'].OutputValue" --output text; }
BUCKET=$(aws cloudformation describe-stacks --region us-west-2 --stack-name induplac-respaldo \
  --query "Stacks[0].Outputs[?OutputKey=='BucketRespaldo'].OutputValue" --output text)
for v in "$BUCKET" "$(salida UserPoolId)" "$(salida ApiUrl)" "$(salida S3Bucket)"; do
  [ -n "$v" ] && [ "$v" != "None" ] || falla "La nube se creo, pero falta un dato de la pila. Manda captura."
done
T1=$(date +%s)

paso "3/6 Cargando los datos y los usuarios del kit"
aws s3 cp --quiet --recursive --region us-west-2 "$K/datos/nube/respaldos/$FECHA/" "s3://$BUCKET/respaldos/$FECHA/"
if [ -n "$(ls -A "$K/datos/edge")" ]; then
  aws s3 cp --quiet --recursive --region us-west-2 "$K/datos/edge/" "s3://$BUCKET/respaldos-edge/"
fi
if [ ! -x "$VENV/bin/python" ] || ! "$VENV/bin/python" -c 'import boto3' 2>/dev/null; then
  python3 -m venv "$VENV"; "$VENV/bin/pip" install --quiet --no-index --find-links "$K/librerias/edge" boto3
fi
# Al repetirlo, los usuarios que ya existen conservan la clave de la vez anterior: no perder ese archivo
if [ -f "$CLAVES" ]; then mv -f "$CLAVES" "$CLAVES.$(date +%s)"; fi
( umask 077; "$VENV/bin/python" "$REPO/backend/scripts/restaurar_respaldo.py" --bucket "$BUCKET" --fecha "$FECHA" \
    --region-destino us-east-1 --pool "$(salida UserPoolId)" > "$CLAVES" 2>&1 ) || { grep -v '^    ' "$CLAVES"; falla "Fallo la restauracion de los datos."; }
grep -vE '^    ' "$CLAVES"
T2=$(date +%s)

paso "4/6 Publicando el dashboard ya compilado"
python3 "$REPO/infra/configurar_dashboard.py" "$K/dashboard/nube" /tmp/dash-kit "$(salida ViteApiUrl)" "$(salida ViteCognitoClientId)" us-east-1 "$VAPID_PUBLICA"
aws s3 sync --quiet --delete /tmp/dash-kit "s3://$(salida S3Bucket)"
T3=$(date +%s)

paso "5/6 Comprobando que la API responde con los datos"
CLAVE_INGESTA="$CLAVE_INGESTA" python3 "$REPO/infra/comprobar_datos.py" "$(salida ApiUrl)" "$FECHA"
rm -f "$MARCA"; FIN=$(date +%s)

paso "6/6 Listo"
{ echo "RECUPERACION DESDE EL KIT · $(TZ=America/Santiago date '+%d/%m/%Y %H:%M')"
  echo "  Crear la nube:              $((T1 - T0)) s"
  echo "  Cargar datos y usuarios:    $((T2 - T1)) s"
  echo "  Publicar el dashboard:      $((T3 - T2)) s"
  echo "  TOTAL: $(( (FIN - T0) / 60 )) min $(( (FIN - T0) % 60 )) s"; } | tee "$HOME/recuperacion-kit-resultados.txt"
echo; echo "Dashboard: $(salida LinkApp)"
echo "Claves temporales de los usuarios (privado): cat $CLAVES"
echo "Claves de la nube: guardar en privado el contenido de ~/induplac-secretos.env"
if [ "${CON_EDGES:-no}" = si ]; then
  echo "Para instalar los Edge: subir labsuser.pem y correr  KIT=$K bash ~/Induplac/infra/instalar_edges.sh"
fi
