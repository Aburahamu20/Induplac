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
rm -rf "$K"; mkdir -p "$K"/{codigo,lambdas,datos/nube,datos/edge,librerias,dashboard}

paso "1/6 Codigo, con historial y con los arreglos hechos en CloudShell"
[ -d "$REPO/.git" ] || falla "~/Induplac no es un clon de git: arma el kit desde el repositorio."
git -C "$REPO" bundle create --quiet "$K/codigo/historial.bundle" --all
git -C "$REPO" diff > "$K/codigo/arreglos-locales.patch"
tar -C "$HOME" --exclude=.git --exclude=node_modules --exclude='dist*' --exclude='.env' --exclude='*.pem' --exclude='*.key' \
  --exclude='secretos.yml' -czf "$K/codigo/induplac-codigo.tar.gz" Induplac
git -C "$REPO" rev-parse HEAD > "$K/codigo/version.txt"

paso "2/6 Lambdas ya empaquetadas"
aws s3 cp --quiet --recursive "s3://induplac-codigo-$CUENTA/$VERSION/" "$K/lambdas/"

paso "3/6 Ultimo respaldo de la nube y de los Edge"
ULT=$(aws s3 ls --region us-west-2 "s3://$BUCKET/respaldos/" | awk '/PRE/{print $2}' | sort | tail -n 1)
[ -n "$ULT" ] || falla "No hay respaldos de la nube."
echo "${ULT%/}" > "$K/datos/fecha.txt"
aws s3 cp --quiet --recursive --region us-west-2 "s3://$BUCKET/respaldos/$ULT" "$K/datos/nube/respaldos/$ULT"
for s in planta oficinas; do
  F=$(aws s3 ls --region us-west-2 "s3://$BUCKET/respaldos-edge/$s/" 2>/dev/null | awk '{print $4}' | sort | tail -n 1 || true)
  if [ -n "$F" ]; then aws s3 cp --quiet --region us-west-2 "s3://$BUCKET/respaldos-edge/$s/$F" "$K/datos/edge/$s/$F"
  else echo "  (sin respaldo del Edge de $s: correr antes infra/respaldo_edges.sh)"; fi
done

paso "4/6 Librerias de Python, para no depender de PyPI"
python3 -m venv /tmp/venv-kit; PIP=/tmp/venv-kit/bin/pip
# Para los Edge: Ubuntu 24.04 (Python 3.12). Son las mismas que usa RECUPERAR.sh
"$PIP" download --quiet --no-cache-dir -d "$K/librerias/edge" --only-binary=:all: --python-version 3.12 \
  --platform manylinux2014_x86_64 --platform manylinux_2_28_x86_64 -r "$REPO/edge/requirements.txt" boto3
# Para el equipo de control (Ansible), con el Python de esta consola
"$PIP" download --quiet --no-cache-dir -d "$K/librerias/control" ansible-core boto3
echo "$(ls "$K/librerias/edge" | wc -l) para los Edge y $(ls "$K/librerias/control" | wc -l) para Ansible"

paso "5/6 Dashboard compilado (el de la nube y el de planta)"
rm -rf /tmp/dash-k; mkdir /tmp/dash-k
tar -C "$REPO/dashboard" --exclude=node_modules --exclude='dist*' --exclude='.env*.local' -cf - . | tar -C /tmp/dash-k -xf -
( cd /tmp/dash-k; export npm_config_cache=/tmp/npm-cache
  npm ci --no-audit --no-fund --silent
  npm run build:planta --silent
  # Con marcas: RECUPERAR.sh las cambia por los valores de la nube nueva, sin volver a compilar
  VITE_FUENTE=api VITE_AUTH=cognito VITE_DEMO=false VITE_API_URL=__INDUPLAC_API_URL__ VITE_COGNITO_CLIENT_ID=__INDUPLAC_CLIENT_ID__ \
  VITE_COGNITO_REGION=__INDUPLAC_REGION__ VITE_VAPID_PUBLICA=__INDUPLAC_VAPID__ npm run build --silent
) > /tmp/dash-k.log 2>&1 || { tail -n 20 /tmp/dash-k.log; falla "No compilo el dashboard."; }
cp -r /tmp/dash-k/dist "$K/dashboard/nube"; cp -r /tmp/dash-k/dist-planta "$K/dashboard/planta"
python3 "$REPO/infra/configurar_dashboard.py" "$K/dashboard/nube" /tmp/dash-k/prueba a b c d
cp "$REPO/infra/recuperar_desde_kit.sh" "$K/RECUPERAR.sh"

cat > "$K/GUIA-DE-RECUPERACION.md" <<FIN
# Guia de recuperacion de Induplac IoT

Kit del ${ULT%/}, version $(cut -c1-7 "$K/codigo/version.txt"). Reconstruye la nube en una cuenta de AWS **vacia**, sin GitHub, npm ni PyPI.

**Las claves NO estan aqui.** Estan en el gestor de contrasenas: CLAVE_INGESTA, CLAVE_BD, llaves VAPID y claves de EMQX.
**Este kit si tiene datos** (correos de los usuarios): guardarlo en privado, nunca en un repositorio publico ni en un grupo.

## Recuperar la nube
1. Entrar a la cuenta nueva de AWS, region **us-east-1**, y abrir CloudShell.
2. Subir este zip con Actions > Upload file.
3. Opcional, para conservar las claves de antes: crear \`~/induplac-secretos.env\` con CLAVE_INGESTA, CLAVE_BD, VAPID_PUBLICA y VAPID_PRIVADA (una por linea, NOMBRE=valor). Si no, se generan nuevas.
4. Correr:
   \`unzip -q ~/$NOMBRE.zip -d ~ && bash ~/$NOMBRE/RECUPERAR.sh\`
   Para crear tambien las 2 EC2 que hacen de Raspberry Pi: \`CON_EDGES=si bash ~/$NOMBRE/RECUPERAR.sh\`
5. Entregar a cada usuario su clave temporal en privado: \`cat ~/claves-temporales.txt\`

## Los Edge
- **Equipos que siguen funcionando:** cambiar AWS_API_URL en \`edge/.env\`, y CLAVE_INGESTA si es nueva, y reiniciar \`induplac-edge\`. Despues: \`recuperar.py reenviar --desde FECHA\`.
- **Equipos nuevos:** subir labsuser.pem a CloudShell y correr \`KIT=~/$NOMBRE bash ~/Induplac/infra/instalar_edges.sh\`. Pide las 2 claves de EMQX.

## Que sigue necesitando internet
- AWS, el broker EMQX y los paquetes de Ubuntu de un Edge nuevo.

## Limites
- Las contrasenas y el MFA no se respaldan: cada usuario los crea de nuevo.
- Con llaves VAPID nuevas, cada celular tiene que volver a activar los avisos.
- RDS no se crea. Los umbrales cambiados estan en el respaldo, pero un RDS nuevo parte con los valores de fabrica.
FIN

paso "6/6 Revisando que no lleve claves y comprimiendo"
mkdir /tmp/rev.$$; trap 'rm -rf "$K" /tmp/rev.$$ /tmp/dash-k /tmp/venv-kit' EXIT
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
( cd "$K" && find . -type f ! -name SHA256SUMS -exec sha256sum {} + > /tmp/sumas.$$ && mv /tmp/sumas.$$ SHA256SUMS )
rm -f "$HOME/$NOMBRE.zip"; ( cd /tmp && zip -qr "$HOME/$NOMBRE.zip" "$NOMBRE" )
unzip -tq "$HOME/$NOMBRE.zip"
printf '\n\033[1;32mListo:\033[0m %s (%s)\n' "$NOMBRE.zip" "$(du -h "$HOME/$NOMBRE.zip" | cut -f1)"
echo "Descargarlo: Actions > Download file > $NOMBRE.zip"
echo "Guardarlo en 2 lugares privados. Despues se puede borrar de CloudShell: rm ~/$NOMBRE.zip"
