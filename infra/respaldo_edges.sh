#!/usr/bin/env bash
# Respaldo diario de los 2 Edge de Induplac a us-west-2. Se corre en CloudShell (us-east-1).
#   bash infra/respaldo_edges.sh             instala el respaldo diario, hace uno ahora y lo revisa
#   bash infra/respaldo_edges.sh simulacro   restaura edge-oficinas desde su respaldo y mide el tiempo
# Copia: lecturas de 5 s, intervalos, alertas, contadores, usuarios de planta (claves cifradas) y auditoria local.
# No copia: sesiones abiertas ni la llave del MFA (queda solo en el equipo).
set -euo pipefail
export AWS_DEFAULT_REGION=us-east-1
paso()  { printf '\n\033[1;36m> %s\033[0m\n' "$*"; }
falla() { printf '\n\033[1;31mX %s\033[0m\n' "$*" >&2; exit 1; }
INV="$HOME/inventario-edge.ini"; A="$HOME/venv-ansible/bin/ansible"; R="$HOME/respaldo-edges-resultados.txt"
[ -x "$A" ] && [ -f "$INV" ] || falla "Primero corre infra/instalar_edges.sh."
cd "$HOME/Induplac/ansible"
BUCKET=$(aws cloudformation describe-stacks --region us-west-2 --stack-name induplac-respaldo \
  --query "Stacks[0].Outputs[?OutputKey=='BucketRespaldo'].OutputValue" --output text)
[ -n "$BUCKET" ] && [ "$BUCKET" != "None" ] || falla "No encuentro el bucket de respaldo en us-west-2."

if [ "${1:-}" = "simulacro" ]; then
  paso "Simulacro: edge-oficinas pierde su base y se restaura desde el respaldo"
  cat > /tmp/simulacro_edge.sh <<'FIN'
set -eu
cd /opt/induplac/repo/edge
PY=/opt/induplac/venv/bin/python
runuser -u induplac -- $PY /opt/induplac/respaldo_edge.py guardar </dev/null
systemctl stop induplac-edge
trap 'systemctl start induplac-edge' EXIT
S=antes-$(date +%s)
for f in edge.db edge.db-wal edge.db-shm; do if [ -f $f ]; then mv $f $f.$S; fi; done
T0=$(date +%s)
if ! runuser -u induplac -- $PY /opt/induplac/respaldo_edge.py restaurar </dev/null; then
  rm -f edge.db edge.db-wal edge.db-shm
  for f in edge.db edge.db-wal edge.db-shm; do if [ -f $f.$S ]; then mv $f.$S $f; fi; done
  echo "FALLO la restauracion: se dejo la base anterior"; exit 1
fi
systemctl start induplac-edge
sleep 3
echo "EDGE RESTAURADO DESDE EL RESPALDO EN $(( $(date +%s) - T0 )) s · servicio: $(systemctl is-active induplac-edge)"
FIN
  { echo; echo "SIMULACRO EDGE · $(TZ=America/Santiago date '+%d/%m/%Y %H:%M')"; } >> "$R"
  IP=$(awk '/^edge-oficinas/{print $2}' "$INV" | cut -d= -f2)
  ssh -i "$HOME/.ssh/labsuser.pem" -o StrictHostKeyChecking=accept-new "ubuntu@$IP" 'sudo bash -s' < /tmp/simulacro_edge.sh 2>&1 | tee -a "$R"
  exit 0
fi

cat > /tmp/respaldo_edge.py <<'PY'
"""Respaldo del Edge a S3 en otra region. Uso: respaldo_edge.py guardar | revisar | restaurar"""
import gzip, os, shutil, sqlite3, sys, tempfile, time
from datetime import datetime, timezone
from pathlib import Path
import boto3

CARPETA = Path(os.environ.get("EDGE_DIR", "/opt/induplac/repo/edge"))
DB = CARPETA / "edge.db"
BUCKET, SEDE = os.environ["BUCKET_RESPALDO"], os.environ["SEDE"]
PREFIJO = f"respaldos-edge/{SEDE}/"
TABLAS = ["lecturas_crudas", "intervalos_15min", "alertas_local", "usuarios", "auditoria_local"]
s3 = boto3.client("s3", region_name="us-west-2")


def contar(ruta):
    con = sqlite3.connect(ruta)
    try:
        if con.execute("PRAGMA integrity_check").fetchone()[0] != "ok":
            sys.exit("La base no pasa la revision de integridad.")
        hay = {f[0] for f in con.execute("SELECT name FROM sqlite_master WHERE type='table'")}
        return {t: con.execute(f"SELECT COUNT(*) FROM {t}").fetchone()[0] for t in TABLAS if t in hay}
    finally:
        con.close()


def texto(c):
    return ", ".join(f"{t}={n}" for t, n in c.items())


def guardar():
    if not DB.exists():
        sys.exit("No existe la base del Edge.")
    t0 = time.time()
    with tempfile.TemporaryDirectory() as tmp:
        copia = Path(tmp) / "edge.db"
        origen, destino = sqlite3.connect(f"file:{DB}?mode=ro", uri=True), sqlite3.connect(copia)
        origen.backup(destino)          # copia consistente sin detener el Edge
        origen.close()
        for t in ("sesiones", "desafios"):
            try:
                destino.execute(f"DELETE FROM {t}")
            except sqlite3.OperationalError:
                pass
        destino.commit(); destino.execute("VACUUM"); destino.close()
        c = contar(copia)
        gz = Path(tmp) / "edge.db.gz"
        with open(copia, "rb") as f, gzip.open(gz, "wb") as g:
            shutil.copyfileobj(f, g)
        clave = f"{PREFIJO}{datetime.now(timezone.utc):%Y-%m-%d}.db.gz"
        s3.put_object(Bucket=BUCKET, Key=clave, Body=gz.read_bytes(), ContentType="application/gzip")
        print(f"guardado {clave} ({gz.stat().st_size / 1e6:.1f} MB, {time.time() - t0:.1f} s): {texto(c)}")


def bajar(destino):
    claves = []
    for p in s3.get_paginator("list_objects_v2").paginate(Bucket=BUCKET, Prefix=PREFIJO):
        claves += [o["Key"] for o in p.get("Contents", [])]
    if not claves:
        sys.exit("No hay respaldos de esta sede.")
    clave = max(claves)
    Path(destino).write_bytes(gzip.decompress(s3.get_object(Bucket=BUCKET, Key=clave)["Body"].read()))
    return clave


def revisar():
    with tempfile.TemporaryDirectory() as tmp:
        ruta = Path(tmp) / "edge.db"
        clave = bajar(ruta)
        print(f"revisado {clave}: se abre bien: {texto(contar(ruta))}")


def restaurar():
    if DB.exists():
        sys.exit("Ya hay una base: muevela antes de restaurar.")
    nueva = DB.with_name("edge.db.restaurando")
    clave = bajar(nueva)
    c = contar(nueva)
    nueva.chmod(0o600)
    nueva.rename(DB)
    print(f"restaurado {clave}: {texto(c)}")


if __name__ == "__main__":
    {"guardar": guardar, "revisar": revisar, "restaurar": restaurar}[sys.argv[1]]()
PY
# La sede y el bucket van fijos en cada equipo
sed -i "s|os.environ\[\"BUCKET_RESPALDO\"\]|os.environ.get(\"BUCKET_RESPALDO\", \"$BUCKET\")|; s|os.environ\[\"SEDE\"\]|os.environ.get(\"SEDE\", \"{{ sede }}\")|" /tmp/respaldo_edge.py

cat > /tmp/respaldo-edges.yml <<'YML'
- hosts: edge
  become: true
  tasks:
    - name: Libreria de AWS en el entorno del Edge
      ansible.builtin.pip: { name: boto3, virtualenv: /opt/induplac/venv, extra_args: --find-links /opt/induplac/librerias }
      become_user: induplac
    - name: Programa de respaldo
      ansible.builtin.template: { src: /tmp/respaldo_edge.py, dest: /opt/induplac/respaldo_edge.py, owner: induplac, group: induplac, mode: "0640" }
    - name: Servicio de respaldo
      ansible.builtin.copy:
        dest: /etc/systemd/system/induplac-respaldo-edge.service
        mode: "0644"
        content: |
          [Unit]
          Description=Induplac IoT - respaldo del Edge a us-west-2
          After=network-online.target
          Wants=network-online.target
          [Service]
          Type=oneshot
          User=induplac
          ExecStart=/opt/induplac/venv/bin/python /opt/induplac/respaldo_edge.py guardar
          PrivateTmp=true
    - name: Todos los dias a las 04:15 (si el equipo estaba apagado, al prender)
      ansible.builtin.copy:
        dest: /etc/systemd/system/induplac-respaldo-edge.timer
        mode: "0644"
        content: |
          [Unit]
          Description=Induplac IoT - respaldo diario del Edge
          [Timer]
          OnCalendar=*-*-* 04:15:00
          Persistent=true
          [Install]
          WantedBy=timers.target
    - name: Activar el respaldo diario
      ansible.builtin.systemd_service: { name: induplac-respaldo-edge.timer, daemon_reload: true, enabled: true, state: started }
    - name: Primer respaldo
      ansible.builtin.command: /opt/induplac/venv/bin/python /opt/induplac/respaldo_edge.py guardar
      become_user: induplac
      register: g
    - name: Bajarlo y comprobar que se abre
      ansible.builtin.command: /opt/induplac/venv/bin/python /opt/induplac/respaldo_edge.py revisar
      become_user: induplac
      register: v
    - name: Resultado
      ansible.builtin.debug: { msg: ["{{ g.stdout }}", "{{ v.stdout }}"] }
YML
paso "Instalando el respaldo diario en los 2 Edge"
"$HOME/venv-ansible/bin/ansible-playbook" -i "$INV" /tmp/respaldo-edges.yml | tee /tmp/salida-respaldo.txt
{ echo; echo "RESPALDO DE LOS EDGE · $(TZ=America/Santiago date '+%d/%m/%Y %H:%M')"; grep -oE '(guardado|revisado) respaldos-edge.*' /tmp/salida-respaldo.txt || true; } >> "$R"
printf '\n\033[1;32mListo.\033[0m Cada sede debe mostrar "guardado" y "se abre bien" con las mismas cantidades.\n'
echo "Para medir una restauracion completa: bash infra/respaldo_edges.sh simulacro"
