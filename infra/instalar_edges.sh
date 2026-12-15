#!/usr/bin/env bash
# Instala los 2 Edge de Induplac en las EC2, desde AWS CloudShell (us-east-1).
# Antes: subir labsuser.pem a CloudShell (Actions > Upload file).
# Uso:   bash infra/instalar_edges.sh
# Sin GitHub: KIT=carpeta-del-kit bash infra/instalar_edges.sh
# Se puede correr de nuevo: si ya esta todo, no cambia nada. Las claves no se muestran en pantalla.
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
paso()  { printf '\n\033[1;36m> %s\033[0m\n' "$*"; }
falla() { printf '\n\033[1;31mX %s\033[0m\n' "$*" >&2; exit 1; }

REPO="$HOME/Induplac"; SECRETOS="$HOME/induplac-secretos.env"
VENV="$HOME/venv-ansible"; CLAVES="$HOME/secretos-edge.yml"; INV="$HOME/inventario-edge.ini"
PEM="$HOME/.ssh/labsuser.pem"

[ -d "$REPO/ansible" ] || falla "No esta ~/Induplac. Esta no es la cuenta donde se creo la nube."
[ -f "$SECRETOS" ]     || falla "No esta ~/induplac-secretos.env. Avisale a Abraham: el tiene la copia."
mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
if [ -f "$HOME/labsuser.pem" ]; then mv -f "$HOME/labsuser.pem" "$PEM"; fi
[ -f "$PEM" ] || falla "Falta labsuser.pem: Learner Lab > AWS Details > Download PEM, y subirlo con Actions > Upload file."
chmod 600 "$PEM"

paso "1/5 Encendiendo las 2 EC2"
ec2() { aws ec2 describe-instances --filters "Name=tag:Name,Values=$1" \
  "Name=instance-state-name,Values=pending,running,stopping,stopped" \
  --query "Reservations[].Instances[].$2 | [0]" --output text; }
P=$(ec2 edge-planta InstanceId); O=$(ec2 edge-oficinas InstanceId)
[ "$P" != "None" ] && [ "$O" != "None" ] || falla "No encuentro edge-planta o edge-oficinas en esta cuenta."
for i in "$P" "$O"; do
  E=$(aws ec2 describe-instances --instance-ids "$i" --query 'Reservations[0].Instances[0].State.Name' --output text)
  if [ "$E" = "stopping" ]; then aws ec2 wait instance-stopped --instance-ids "$i"; fi
done
aws ec2 start-instances --instance-ids "$P" "$O" >/dev/null
aws ec2 wait instance-running --instance-ids "$P" "$O"
IP_P=$(ec2 edge-planta PublicIpAddress); IP_O=$(ec2 edge-oficinas PublicIpAddress)
echo "edge-planta $IP_P · edge-oficinas $IP_O"
cat > "$INV" <<FIN
[edge]
edge-planta    ansible_host=$IP_P  sede=planta    local_id=local1
edge-oficinas  ansible_host=$IP_O  sede=oficinas  local_id=local2
FIN

paso "2/5 Claves del broker EMQX (no se ven mientras las pegas)"
umask 077
if [ -f "$CLAVES" ]; then
  echo "Ya estan guardadas. Para cambiarlas: rm ~/secretos-edge.yml y correr de nuevo."
else
  read -rs -p "Clave de edge-local1 (Planta): " M1; echo
  read -rs -p "Clave de edge-local2 (Oficinas): " M2; echo
  [ -n "$M1" ] && [ -n "$M2" ] || falla "Faltan las claves de EMQX (estan en ansible/secretos.yml del PC de Abraham)."
  . "$SECRETOS"
  M1="$M1" M2="$M2" CI="$CLAVE_INGESTA" python3 - > "$CLAVES" <<'PY'
import json, os
# JSON es YAML valido: asi ninguna clave con simbolos rompe el archivo
print(json.dumps({"clave_ingesta": os.environ["CI"],
                  "mqtt_claves": {"local1": os.environ["M1"], "local2": os.environ["M2"]}}))
PY
fi
umask 022

paso "3/5 Preparando Ansible"
if [ ! -x "$VENV/bin/ansible-playbook" ]; then
  python3 -m venv "$VENV"
  { [ -n "${KIT:-}" ] && "$VENV/bin/pip" install --quiet --no-index --find-links "$KIT/librerias/control" ansible-core boto3; } \
    || "$VENV/bin/pip" install --quiet --no-cache-dir ansible-core boto3
fi
DEL_KIT=()
if [ -n "${KIT:-}" ]; then
  KIT=$(cd "$KIT" && pwd)
  DEL_KIT=(-e "codigo_local=$KIT/codigo/induplac-codigo.tar.gz" -e "librerias_local=$KIT/librerias/edge" -e "dashboard_local=$KIT/dashboard/planta")
fi
export PATH="$VENV/bin:$PATH" npm_config_cache=/tmp/npm-cache
API=$(aws cloudformation describe-stacks --stack-name induplac \
  --query "Stacks[0].Outputs[?OutputKey=='ApiUrl'].OutputValue" --output text)
[ -n "$API" ] && [ "$API" != "None" ] || falla "No encuentro la URL de la API en la pila induplac."
echo "API: $API"
cd "$REPO/ansible"
echo "Esperando que las EC2 acepten SSH..."
ansible edge -i "$INV" -m ansible.builtin.wait_for_connection -a "timeout=240" >/dev/null \
  || falla "No pude entrar por SSH. Revisa que el PEM sea el del lab de Abraham."

paso "4/5 Instalando los Edge (varios minutos; incluye compilar el dashboard de planta)"
ansible-playbook -i "$INV" edge-baseline.yml -e "@$CLAVES" -e "aws_api_url=$API" \
  -e edge_dashboard=true -e edge_demo=true ${DEL_KIT[@]+"${DEL_KIT[@]}"}
rm -rf "$REPO/dashboard/node_modules"   # CloudShell solo tiene 1 GB

paso "5/5 Comprobando"
sleep 45
ansible edge -i "$INV" -b -m ansible.builtin.shell -a \
  "systemctl is-active induplac-edge; journalctl -u induplac-edge -n 200 -o cat --no-pager | grep -E 'Conectado|restaurad|WARNING|ERROR|lectura seq' | tail -n 8" || true
printf '\n\033[1;32mListo.\033[0m Debe decir "active" en las dos sedes y "historia restaurada desde la nube".\n'
echo 'Las lineas "lectura seq=..." aparecen cuando los 2 Wokwi estan en Play.'
echo "Para el tunel del dashboard de planta: IP de edge-planta = $IP_P"
