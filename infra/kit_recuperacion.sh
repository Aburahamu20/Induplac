#!/usr/bin/env bash
# Kit de recuperacion de Induplac: un .zip para guardar FUERA de AWS y de GitHub. Se corre en CloudShell.
#   bash infra/kit_recuperacion.sh
# Solo lee: no cambia nada en AWS. No incluye claves, pero si datos (correos de usuarios): guardarlo en privado.
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
paso()  { printf '\n\033[1;36m> %s\033[0m\n' "$*"; }
falla() { printf '\n\033[1;31mX %s\033[0m\n' "$*" >&2; exit 1; }
REPO="$HOME/Induplac"; FECHA=$(TZ=America/Santiago date +%F); NOMBRE="kit-induplac-$FECHA"; K="/tmp/$NOMBRE"
CUENTA=$(aws sts get-caller-identity --query Account --output text)
sal() { aws cloudformation describe-stacks --region "$1" --stack-name "$2" --query "Stacks[0].$3" --output text; }
BUCKET=$(sal us-west-2 induplac-respaldo "Outputs[?OutputKey=='BucketRespaldo'].OutputValue")
VERSION=$(sal us-east-1 induplac "Parameters[?ParameterKey=='CodigoVersion'].ParameterValue")
rm -rf "$K"; mkdir -p "$K"/{codigo,lambdas,datos/nube,datos/edge}

paso "1/4 Codigo, con historial y con los arreglos hechos en CloudShell"
git -C "$REPO" bundle create --quiet "$K/codigo/historial.bundle" --all
git -C "$REPO" diff > "$K/codigo/arreglos-locales.patch"
tar -C "$HOME" --exclude=.git --exclude=node_modules --exclude='dist*' --exclude='.env' --exclude='*.pem' --exclude='*.key' \
  --exclude='secretos.yml' -czf "$K/codigo/induplac-codigo.tar.gz" Induplac
git -C "$REPO" rev-parse HEAD > "$K/codigo/version.txt"

paso "2/4 Lambdas ya empaquetadas"
aws s3 cp --quiet --recursive "s3://induplac-codigo-$CUENTA/$VERSION/" "$K/lambdas/"

paso "3/4 Ultimo respaldo de la nube y de los Edge"
ULT=$(aws s3 ls --region us-west-2 "s3://$BUCKET/respaldos/" | awk '/PRE/{print $2}' | sort | tail -n 1)
[ -n "$ULT" ] || falla "No hay respaldos de la nube."
aws s3 cp --quiet --recursive --region us-west-2 "s3://$BUCKET/respaldos/$ULT" "$K/datos/nube/respaldos/$ULT"
for s in planta oficinas; do
  F=$(aws s3 ls --region us-west-2 "s3://$BUCKET/respaldos-edge/$s/" 2>/dev/null | awk '{print $4}' | sort | tail -n 1 || true)
  if [ -n "$F" ]; then aws s3 cp --quiet --region us-west-2 "s3://$BUCKET/respaldos-edge/$s/$F" "$K/datos/edge/$s/$F"
  else echo "  (sin respaldo del Edge de $s: correr antes infra/respaldo_edges.sh)"; fi
done

cat > "$K/GUIA-DE-RECUPERACION.md" <<FIN
# Guia de recuperacion de Induplac IoT

Kit del $FECHA, version $(cut -c1-7 "$K/codigo/version.txt"). Sirve para reconstruir la nube en otra cuenta de AWS **sin GitHub**.

**Las claves NO estan aqui.** Estan en el gestor de contrasenas: CLAVE_INGESTA, llaves VAPID y claves de EMQX.
**Este kit si tiene datos** (correos de los usuarios): guardarlo en privado, nunca en un repositorio publico ni en un grupo.

## Pasos
1. Entrar a la cuenta nueva de AWS, region us-east-1, y abrir CloudShell.
2. Subir este zip con Actions > Upload file y descomprimir: \`unzip $NOMBRE.zip\`
3. Sacar el codigo: \`tar -xzf $NOMBRE/codigo/induplac-codigo.tar.gz -C ~\`
4. Para conservar las claves de antes, crear \`~/induplac-secretos.env\` con CLAVE_INGESTA, CLAVE_BD, VAPID_PUBLICA y VAPID_PRIVADA. Si no, se generan nuevas.
5. Crear la nube: \`cd ~/Induplac && CON_EDGES=si bash infra/desplegar.sh\`
6. Subir los datos al bucket de respaldo nuevo (el nombre sale en el paso anterior, "Primer respaldo hecho en..."):
   \`aws s3 sync --region us-west-2 ~/$NOMBRE/datos/nube/ s3://BUCKET_NUEVO/\`
7. Restaurar los datos y usuarios:
   \`pip install --user boto3; cd ~/Induplac/backend/scripts && python3 restaurar_respaldo.py --bucket BUCKET_NUEVO --region-destino us-east-1 --fecha ${ULT%/} --pool USER_POOL_NUEVO\`
   Muestra una clave temporal por usuario: entregarlas en privado.
8. Publicar el dashboard (valores del resumen del paso 5):
   \`cd ~/Induplac/dashboard && npm ci && VITE_FUENTE=api VITE_AUTH=cognito VITE_DEMO=false VITE_COGNITO_REGION=us-east-1 VITE_API_URL=... VITE_COGNITO_CLIENT_ID=... VITE_VAPID_PUBLICA=... npm run build && aws s3 sync dist s3://S3_BUCKET --delete\`
9. Los Edge fisicos que sigan funcionando solo necesitan la URL nueva en \`edge/.env\` (AWS_API_URL) y reiniciar el servicio. Despues: \`recuperar.py reenviar --desde FECHA\`.

## Limites conocidos
- Todavia descarga librerias publicas de npm y PyPI.
- Ansible instala los Edge nuevos desde el repositorio: sin GitHub hay que cambiar repo_url por otro repositorio.
- Las contrasenas y el MFA no se respaldan: cada usuario los crea de nuevo.
- Los umbrales cambiados estan en el respaldo, pero si se crea RDS hay que revisarlos, porque parte con los valores de fabrica.
FIN

paso "4/4 Revisando que no lleve claves y comprimiendo"
mkdir /tmp/rev.$$; trap 'rm -rf "$K" /tmp/rev.$$' EXIT
tar -xzf "$K/codigo/induplac-codigo.tar.gz" -C /tmp/rev.$$
for a in "$HOME/induplac-secretos.env" "$HOME/secretos-edge.yml"; do
  [ -f "$a" ] || continue
  python3 - "$a" "$K" /tmp/rev.$$ <<'P' || falla "El kit contenia una clave: no se creo el archivo."
import json, os, sys
t = open(sys.argv[1], encoding="utf-8").read()
if sys.argv[1].endswith(".yml"):
    d = json.loads(t); claves = [d["clave_ingesta"], *d["mqtt_claves"].values()]
else:
    claves = [l.split("=", 1)[1].strip() for l in t.splitlines() if "=" in l and not l.startswith(("#", "VAPID_PUBLICA"))]
claves = [c.encode() for c in claves if len(c) >= 4]
for base in sys.argv[2:]:
    for r, _, fs in os.walk(base):
        for f in fs:
            b = open(os.path.join(r, f), "rb").read()
            if any(c in b for c in claves):
                print("Clave encontrada en", f); sys.exit(1)
P
done
( cd "$K" && find . -type f ! -name SHA256SUMS -exec sha256sum {} + > SHA256SUMS )
rm -f "$HOME/$NOMBRE.zip"; ( cd /tmp && zip -qr "$HOME/$NOMBRE.zip" "$NOMBRE" )
unzip -tq "$HOME/$NOMBRE.zip"
printf '\n\033[1;32mListo:\033[0m %s (%s)\n' "$NOMBRE.zip" "$(du -h "$HOME/$NOMBRE.zip" | cut -f1)"
echo "Descargarlo: Actions > Download file > $NOMBRE.zip"
echo "Guardarlo en 2 lugares privados. Despues se puede borrar de CloudShell: rm ~/$NOMBRE.zip"
