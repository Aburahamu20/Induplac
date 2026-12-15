#!/usr/bin/env bash
# Simulacro de recuperacion de Induplac, desde CloudShell (us-east-1). Correr DESPUES de infra/instalar_edges.sh.
#   bash infra/simulacro.sh
# No toca los datos reales: restaura en tablas "-simulacro" de us-west-2 y al final borra solo esas.
# Deja los tiempos en ~/simulacro-resultados.txt
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
paso()  { printf '\n\033[1;36m> %s\033[0m\n' "$*"; }
falla() { printf '\n\033[1;31mX %s\033[0m\n' "$*" >&2; exit 1; }
REPO="$HOME/Induplac"; PY="$HOME/venv-ansible/bin/python"; PEM="$HOME/.ssh/labsuser.pem"
R="$HOME/simulacro-resultados.txt"
[ -x "$PY" ] && [ -f "$PEM" ] || falla "Primero corre infra/instalar_edges.sh."
BUCKET=$(aws cloudformation describe-stacks --region us-west-2 --stack-name induplac-respaldo \
  --query "Stacks[0].Outputs[?OutputKey=='BucketRespaldo'].OutputValue" --output text)
echo "SIMULACRO INDUPLAC · $(TZ=America/Santiago date '+%d/%m/%Y %H:%M')" > "$R"

paso "1/4 Respaldo de us-east-1 a us-west-2"
T=$(date +%s)
ERR=$(aws lambda invoke --function-name induplac-respaldo --cli-read-timeout 310 /tmp/respaldo.json \
  --query FunctionError --output text)
[ "$ERR" = "None" ] || { cat /tmp/respaldo.json; falla "La Lambda de respaldo fallo."; }
{ echo; echo "1) RESPALDO: $(( $(date +%s) - T )) s"; python3 -m json.tool /tmp/respaldo.json; } | tee -a "$R"

paso "2/4 Restaurar en us-west-2 (tablas -simulacro)"
cd "$REPO/backend/scripts"
{ echo; echo "2) RESTAURACION EN US-WEST-2"; } >> "$R"
"$PY" restaurar_respaldo.py --bucket "$BUCKET" --region-destino us-west-2 --sufijo simulacro | tee -a "$R"
for t in $(aws dynamodb list-tables --region us-west-2 --query 'TableNames[]' --output text); do
  case "$t" in induplac-*-simulacro) aws dynamodb delete-table --region us-west-2 --table-name "$t" >/dev/null && echo "borrada $t";; esac
done

paso "3/4 y 4/4 Se rompe el Edge de Oficinas, se restaura solo y reenvia su historia"
IP=$(aws ec2 describe-instances --filters "Name=tag:Name,Values=edge-oficinas" "Name=instance-state-name,Values=running" \
  --query 'Reservations[].Instances[].PublicIpAddress | [0]' --output text)
[ "$IP" != "None" ] || falla "edge-oficinas no esta encendida."
ssh -i "$PEM" -o StrictHostKeyChecking=accept-new "ubuntu@$IP" 'sudo bash -s' <<'FIN' 2>&1 | tee -a "$R"
cd /opt/induplac/repo/edge || exit 1
systemctl stop induplac-edge
S=antes-$(date +%s)
for f in edge.db edge.db-wal edge.db-shm; do [ -f $f ] && mv $f $f.$S; done
T0=$(date +%s)
systemctl start induplac-edge
L=""
for i in $(seq 1 150); do
  L=$(journalctl -u induplac-edge --since @$T0 -o cat --no-pager | grep 'historia restaurada' | tail -n 1)
  [ -n "$L" ] && break
  sleep 2
done
echo; echo "3) EDGE ROTO: $(( $(date +%s) - T0 )) s - ${L:-NO se restauro en 5 min}"
[ -n "$L" ] || exit 1
D=$(date -d '2 days ago' +%F); T1=$(date +%s)
echo; echo "4) REENVIO DESDE $D"
sudo -u induplac /opt/induplac/venv/bin/python recuperar.py reenviar --desde $D </dev/null
echo "Tardo $(( $(date +%s) - T1 )) s · Edge: $(systemctl is-active induplac-edge)"
FIN
printf '\n\033[1;32mListo.\033[0m Resultados en ~/simulacro-resultados.txt\n'
