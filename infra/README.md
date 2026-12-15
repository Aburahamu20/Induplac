# ☁️ `infra/`: toda la nube con un comando (CloudFormation)

> Tarea 68. El 12/12/2026 el Learner Lab de Felipe se desactivó (presupuesto agotado) y se perdió toda la nube. Esta carpeta la recrea **en cualquier Learner Lab, con un solo comando**, en vez de una noche de clics. Es también el caso real de [`docs/continuidad.md`](../docs/continuidad.md).

> No confundir con [`infrastructure/`](../infrastructure/README.md), que es el **diseño** de la red (VLAN, VPN, VPC). Esta carpeta es la nube del prototipo **como código**.

| Archivo | Qué es |
|---|---|
| [`plantilla.yaml`](plantilla.yaml) | La nube en **us-east-1**: 5 tablas DynamoDB, 4 Lambdas, API HTTP con el *authorizer* de Cognito, Cognito con sus 4 grupos, bucket del dashboard, reglas de EventBridge y, si se pide, RDS y las 2 EC2 del Edge |
| [`respaldo-us-west-2.yaml`](respaldo-us-west-2.yaml) | El bucket del respaldo diario en **us-west-2** (tarea 65) |
| [`desplegar.sh`](desplegar.sh) | Empaqueta las Lambdas, crea las dos pilas y muestra lo que hay que poner en GitHub |
| [`crear_usuario.sh`](crear_usuario.sh) | Crea una cuenta del dashboard (Cognito manda la clave temporal por correo) |
| [`instalar_edges.sh`](instalar_edges.sh) | Instala los 2 Edge con Ansible **desde CloudShell** (sin WSL), con el dashboard de planta |
| [`simulacro.sh`](simulacro.sh) | Respalda, restaura en tablas de prueba, rompe el Edge de Oficinas y mide los tiempos |
| [`respaldo_edges.sh`](respaldo_edges.sh) | Respaldo diario de cada Edge a us-west-2. Con `simulacro`, restaura Oficinas y mide |
| [`otra_region.sh`](otra_region.sh) | La nube completa en us-west-2. Con `activar` pasa los Edge allá y con `volver` regresan |
| [`kit_recuperacion.sh`](kit_recuperacion.sh) | Un `.zip` con código, Lambdas, librerías, dashboard compilado y datos, para guardar fuera de AWS y GitHub |
| [`recuperar_desde_kit.sh`](recuperar_desde_kit.sh) | Va en el kit como `RECUPERAR.sh`: reconstruye todo en una cuenta vacía con un comando, sin GitHub, npm ni PyPI |
| [`configurar_dashboard.py`](configurar_dashboard.py), [`comprobar_datos.py`](comprobar_datos.py) | Los usan los scripts anteriores |

```
desplegar.sh (CloudShell)
 ├─ secretos nuevos (o los de antes) → ~/induplac-secretos.env
 ├─ .zip de las Lambdas → s3://induplac-codigo-<cuenta>/<commit>/
 ├─ pila "induplac-respaldo" (us-west-2) → bucket de respaldo
 └─ pila "induplac" (us-east-1) → todo lo demás, con LabRole (el lab no deja crear roles)
```

**Qué NO hace la plantilla** (va después, en los pasos 4 a 7): cargar las variables en GitHub y publicar el dashboard, crear los usuarios, configurar los Edge con Ansible y cargar la historia. El broker MQTT (EMQX) está fuera de AWS y no se toca.

---

## Paso a paso (lab nuevo)

Lo hace quien tenga el lab, con el repo clonado en CloudShell. Anota la **hora de inicio** para la defensa.

### 1. Abrir el lab y CloudShell
1. AWS Academy → Learner Lab → **Start Lab** → esperar el punto verde → **AWS**.
2. Arriba a la derecha, región **N. Virginia (us-east-1)**.
3. Ícono **CloudShell** (`>_`, barra de arriba). Se abre una terminal con la AWS CLI ya conectada a tu lab.

### 2. Crear la nube
```bash
git clone https://github.com/Aburahamu20/Induplac.git
cd Induplac
CON_EDGES=si bash infra/desplegar.sh
```
- Toma **~5 minutos** (con RDS, ~15). Al final dice cuánto tardó: **anótalo**.
- `CON_EDGES=si` crea también las 2 EC2 que simulan las Raspberry Pi. Sin eso, solo la nube.
- **RDS** (pantalla Umbrales) se agrega con `CON_RDS=si CON_EDGES=si bash infra/desplegar.sh`. Cobra por hora: prenderlo para la demo y después volver a correr `CON_EDGES=si bash infra/desplegar.sh` (sin `CON_RDS=si`), que lo borra y conserva los Edge (el esquema se recrea solo la próxima vez). Sin RDS, las alertas usan los umbrales por defecto.
- **Si tienes las llaves de avisos de antes**, ponlas delante para que no cambien: `VAPID_PUBLICA=... VAPID_PRIVADA=... bash infra/desplegar.sh`. Si no, se generan nuevas y cada celular vuelve a tocar "Activar avisos".
- Se puede correr las veces que se quiera: si nada cambió, no cambia nada.

**Si falla:** CloudFormation → pila `induplac` → pestaña **Events** → el primer `CREATE_FAILED` dice por qué. Si quedó en `ROLLBACK_COMPLETE`, borrar la pila (`aws cloudformation delete-stack --stack-name induplac`) y correr de nuevo.

### 3. Guardar los secretos
```bash
cat ~/induplac-secretos.env
```
Tiene la clave del Edge (`CLAVE_INGESTA`), las llaves VAPID y la clave de RDS. **Cópialo a un lugar privado** (gestor de contraseñas o nota privada). **No** al grupo, al chat ni al repo. Si se pierde la cuenta, se pierde también este archivo.

### 4. GitHub y el dashboard
1. GitHub → **Settings → Secrets and variables → Actions → Variables**: reemplazar las 4 que imprimió el script (`VITE_API_URL`, `VITE_COGNITO_CLIENT_ID`, `S3_BUCKET`, `VITE_VAPID_PUBLICA`).
2. Misma pantalla → **Secrets**: `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` y `AWS_SESSION_TOKEN` del lab nuevo (Learner Lab → **AWS Details → AWS CLI → Show**). Vencen cada ~4 h.
3. **Actions → Deploy → Run workflow**, `que = todo`, `login = cognito`.
4. Abrir el **Link de la app** que mostró el script. El link de instalar y el QR cambiaron: hay que **regenerar `docs/app/qr-instalar.png`** con el link nuevo (pásaselo a Claude).

### 5. Usuarios
```bash
bash infra/crear_usuario.sh abraham correo@duocuc.cl admin-general todas
```
Cognito manda la clave temporal **al correo**: nadie la ve ni la escribe en el chat. Con ese admin, el resto de las cuentas se crean desde el dashboard (pantalla **Usuarios**), igual que antes:

| Persona | Grupo | Sede |
|---|---|---|
| Abraham, Felipe | `admin-general` | `todas` |
| Bárbara | `admin-sede` | `planta` |
| Seba | `admin-sede` | `oficinas` |
| Lisandra | `operario` | `planta` |

En el celular: desinstalar la app vieja, instalar desde el link nuevo, entrar (clave temporal → clave nueva → MFA) y **Más → 🔔 Activar avisos**.

### 6. Los Edge
**Lo más simple, desde CloudShell:** subir `labsuser.pem` (**AWS Details → Download PEM**) con *Actions → Upload file* y correr:
```bash
bash infra/instalar_edges.sh
```
Pide las 2 claves de EMQX (no se ven). Después, para dejar su respaldo diario: `bash infra/respaldo_edges.sh`.

**A mano, desde WSL:**
1. Learner Lab → **AWS Details → Download PEM** → `~/.ssh/labsuser.pem` (`chmod 600`).
2. En [`ansible/inventario.ini`](../ansible/inventario.ini), las IP que mostró el script (no subirlas al repo).
3. En `ansible/secretos.yml`, `clave_ingesta` = la `CLAVE_INGESTA` del paso 3.
4. Correr con la URL nueva de la API:
   ```bash
   cd ansible
   ansible-playbook edge-baseline.yml -e @secretos.yml -e aws_api_url=<API (Edge) del script>
   ```
   Y actualizar `aws_api_url` en [`ansible/group_vars/edge.yml`](../ansible/group_vars/edge.yml) en un PR.

### 7. Historia y prueba final
- **Historia:** si los Edge viejos ya no existen, cargarla con el simulador (`backend/README.md` §5): `python simular_edge.py --url <API> --clave <CLAVE_INGESTA>`. Si un Edge sigue vivo, que la reenvíe: `recuperar.py reenviar` (`edge/README.md`).
- **Probar:** `curl <API>/health` → `{"ok": true}` · entrar al dashboard · Lambda `induplac-avisos` → Test `{"tipo": "prueba", "local_id": "local1"}` → llega el aviso · en S3 de us-west-2 aparece `respaldos/<fecha>/`.
- **Anotar la hora de término** en [`docs/continuidad.md`](../docs/continuidad.md) (caso real del 12/12).

---

## Cuidar el presupuesto (US$50 por lab)

El contador del lab **se actualiza cada 8 a 12 horas**: puede marcar menos de lo que de verdad se gastó (así se perdió el lab del 12/12).
- **End Lab** al terminar cada sesión: apaga las EC2 (las tablas, las Lambdas y la API quedan).
- **RDS solo para la demo**: correr `CON_EDGES=si bash infra/desplegar.sh` para borrarlo sin tocar los Edge.
- DynamoDB on-demand, Lambda, API HTTP y S3 cuestan centavos con este uso.

## Qué es distinto respecto a la nube anterior

| Qué | Antes (lab de Felipe) | Ahora |
|---|---|---|
| Creación | A mano, siguiendo `backend/README.md` | `infra/desplegar.sh` |
| Bucket del dashboard | `induplac-dashboard-aslfb` | `induplac-dashboard-<cuenta>` |
| URL de la API, user pool, client id | Los del lab de Felipe | Nuevos (los imprime el script) |
| Grupo `administrador` (viejo) | Existía, por compatibilidad | No se crea: se usa `admin-general` |
| Protección contra borrado de `induplac-auditoria` | Puesta en la consola | La pone el script después de crear la pila |

**Si falla us-east-1:** `bash infra/otra_region.sh` crea la nube en us-west-2 y `bash infra/otra_region.sh activar` le pasa los Edge. Para regresar, siempre `bash infra/otra_region.sh volver`.

**Si us-east-1 no responde,** el mismo comando se corre desde CloudShell de **us-west-2**, con `~/Induplac` (del repo o del kit) y `~/induplac-secretos.env`. Para probar ese camino: `SIN_PRINCIPAL=si bash infra/otra_region.sh`.

**Recuperar solo con el kit** (cuenta vacía, CloudShell en us-east-1): subir el zip y correr
```bash
unzip -q ~/kit-induplac-FECHA.zip -d ~ && bash ~/kit-induplac-FECHA/RECUPERAR.sh
```
Se detiene sin cambiar nada si la cuenta ya tiene una nube de Induplac.

**Limitación:** el respaldo en us-west-2 sigue en la **misma cuenta**. Para cubrir eso está el kit (`infra/kit_recuperacion.sh`): tiene los correos de los usuarios, así que se guarda en privado. En producción iría en otra cuenta de AWS (ver [`docs/continuidad.md`](../docs/continuidad.md)).
