# ☁️ Backend AWS — Induplac IoT (MVP de la demo)

Tarea 5 de `docs/EN-CURSO.md` (Abraham y Felipe). API de la nube que recibe los intervalos del Edge y responde al dashboard de gerencia con el contrato de [`docs/api-dashboard.md`](../docs/api-dashboard.md).

```
Edge (o simular_edge.py) ──POST /intervalos──► API Gateway (HTTP API) ──► Lambda induplac-api ──► DynamoDB
Dashboard (VITE_FUENTE=api) ──GET /api/...───►                                                   ├─ induplac-intervalos
                                                                                                  └─ induplac-alertas
```

| Archivo | Qué es |
| :--- | :--- |
| `lambda_api/lambda_function.py` | Lambda única: ingesta, reglas de alerta y consulta del dashboard |
| `scripts/simular_edge.py` | Simulador del Edge: carga historia y manda el intervalo actual (solo biblioteca estándar) |

## Simplificaciones del MVP (respecto al diseño)

| Diseño (`CONTEXTO.md`, ADR) | MVP de la demo | Por qué |
| :--- | :--- | :--- |
| Alertas, usuarios y umbrales en **RDS** | Alertas en la tabla DynamoDB `induplac-alertas`; umbrales en el código. **Desde el 20/10:** RDS existe con la configuración (permisos, umbrales y catálogo) y se lee con la Lambda `induplac-config` (ver `lambda_config/`) | Las alertas quedan en DynamoDB para que funcionen con RDS apagado |
| Ingesta autenticada con **IAM de mínimo privilegio** | Clave compartida en la cabecera `x-induplac-key` (variable `CLAVE_INGESTA`) | El Learner Lab no permite crear usuarios ni roles IAM; solo existe `LabRole` |
| Login de gerencia con **Cognito + MFA** | El dashboard usa el login simulado (`VITE_AUTH=simulada`) y la API de consulta aún no valida el token | **21/10:** el dashboard ya usa **Cognito con MFA** (`VITE_AUTH=cognito`); permisos según el grupo de Cognito. Falta que la API valide el token |
| **VPN + API Gateway privada** | API Gateway pública con HTTPS | Decisión del 2026-10-14 (ADR-02) |

## Formato de la ingesta (`POST /intervalos`)

Cabecera obligatoria: `x-induplac-key: <CLAVE_INGESTA>`. Lote de hasta 50 registros de un mismo local.

```json
{
  "batch_id": "local1-2026-10-17T23:00:00Z",
  "local_id": "local1",
  "historico": false,
  "records": [
    {
      "inicio_intervalo": "2026-10-17T23:00:00Z",
      "energia_kw": 38.2,
      "energia_kw_max": 41.0,
      "agua_m3h": 0.95,
      "agua_m3": 0.2375,
      "uv_max": 6.4,
      "produccion_mes": 215,
      "produccion_anual": 3465,
      "hh_sin_incidentes": 8800,
      "dias_sin_incidentes": 53
    }
  ]
}
```

- `agua_m3` = consumo dentro del intervalo (m³). La Lambda suma los del día para `agua_m3_dia`.
- Local 2 manda además `energia_climatizacion_kw` y `energia_iluminacion_kw`, y no manda UV ni producción.
- Upsert por `local_id + inicio_intervalo`: reenviar el mismo intervalo **no lo duplica** (ADR-05).
- `historico: true` guarda sin evaluar alertas (carga inicial de historia).
- `alertas` (opcional): alertas que generó el Edge, también sin internet. Se guardan con `origen = edge` y el mismo id `local_id:variable:inicio_intervalo`, así no se duplican con las que evalúa la Lambda. Si llegan como `reconocida`, se respeta.
- Cada intervalo nuevo se evalúa con las reglas de §8.2; las alertas se guardan con la llave `local_id:variable:inicio_intervalo` (ADR-06).
- **`GET /edge/historia?local_id=&desde=&hasta=`** (tarea 66), con la misma cabecera `x-induplac-key`: devuelve los intervalos y las alertas de la sede en ese rango (máximo 8 días por llamada). La usa un **Edge nuevo** para restaurarse solo desde la nube (`edge/recuperar.py`). Para devolverle la historia a una nube restaurada, el Edge reenvía por `POST /intervalos` con `historico: true`.

## Puesta en marcha en el Learner Lab (paso a paso)

> **Desde el 12/12 (tarea 68), todo esto se hace con un comando:** `bash infra/desplegar.sh` en AWS CloudShell. Ver [`infra/README.md`](../infra/README.md). Los pasos de abajo quedan para entender cada pieza o arreglar una sola a mano.

Todo en la cuenta de **una** persona, región **us-east-1**.

### 1. Tablas DynamoDB (Capacity mode: On-demand)
| Tabla | Partition key | Sort key |
| :--- | :--- | :--- |
| `induplac-intervalos` | `local_id` (String) | `inicio_intervalo` (String) |
| `induplac-alertas` | `local_id` (String) | `id` (String) |

### 2. Lambda
1. **Lambda → Create function → Author from scratch**.
2. Nombre `induplac-api`, runtime **Python 3.12**.
3. **Change default execution role → Use an existing role → `LabRole`**.
4. En el editor, reemplazar el contenido de `lambda_function.py` por el de este repo y **Deploy**.
5. **Configuration → Environment variables**: `CLAVE_INGESTA` = una clave larga inventada (no subirla al repo).
6. **Configuration → General configuration**: Timeout **30 s** (la carga de historia escribe lotes de 50).

### 3. API Gateway (HTTP API)
1. **API Gateway → Create API → HTTP API → Build**.
2. **Add integration → Lambda → `induplac-api`**. Nombre `induplac-http`.
3. Rutas: método **ANY**, ruta **`/{proxy+}`** (todas las rutas van a la misma Lambda).
4. Stage **`$default`** con auto-deploy.
5. **CORS**: Allow origin `*`; Allow headers `content-type, authorization, x-induplac-key`; Allow methods `GET, POST, OPTIONS`.
6. Copiar la **Invoke URL** (ej. `https://abc123.execute-api.us-east-1.amazonaws.com`).

### 4. Probar
```powershell
# Debe responder {"ok": true}
curl.exe https://abc123.execute-api.us-east-1.amazonaws.com/health
```

### 5. Cargar datos con el simulador del Edge
```powershell
cd backend\scripts
python simular_edge.py --url https://abc123.execute-api.us-east-1.amazonaws.com --clave LA_CLAVE
```
La primera vez carga 29 días de historia (necesarios para la regla de energía de 4 semanas) y luego manda el intervalo actual cada 20 s. Para mostrar una alerta: agregar `--uv 9.5 --sin-historia`.

### 6. Dashboard leyendo de AWS
Crear `dashboard/.env.local` (no se sube al repo):
```bash
VITE_FUENTE=api
VITE_API_URL=https://abc123.execute-api.us-east-1.amazonaws.com/api
VITE_AUTH=simulada
VITE_DEMO=false
```
y reiniciar `npm run dev`.

### 7. Publicar el dashboard de gerencia en S3
1. En `dashboard/`, con el `.env.local` del paso 6: `npm run build` (genera `dist/`).
2. **S3 → Create bucket**: nombre único (ej. `induplac-dashboard-xxxx`), us-east-1, **desmarcar "Block all public access"**.
3. **Permissions → Bucket policy**: lectura pública solo de objetos:
   ```json
   {
     "Version": "2012-10-17",
     "Statement": [{
       "Sid": "LecturaPublicaDashboard",
       "Effect": "Allow",
       "Principal": "*",
       "Action": "s3:GetObject",
       "Resource": "arn:aws:s3:::NOMBRE-DEL-BUCKET/*"
     }]
   }
   ```
4. **Upload**: el contenido de `dist/` (`index.html` y la carpeta `assets`), no la carpeta `dist`.
5. Abrir **`https://NOMBRE-DEL-BUCKET.s3.us-east-1.amazonaws.com/index.html`**. Tiene que ser **HTTPS**: el login usa Web Crypto, que el navegador solo permite en contextos seguros (por eso no se usa el *static website hosting* de S3, que es HTTP).

Cada vez que cambie el dashboard: `npm run build` y volver a subir `index.html` y `assets`.

### 8. Avisos al celular (tareas 60 y 61)

Cuando se crea una **alerta nueva**, o una **sede deja de enviar datos** (y cuando vuelve), llega una notificación al celular de quien activó los avisos en la app (Más → 🔔 Activar avisos). Cada persona recibe solo los avisos de sus sedes.

```
Alerta nueva ── induplac-api ──(invoca, sin esperar)──► induplac-avisos ──Web Push──► celulares
EventBridge (cada 5 min) ───────────────────────────► induplac-avisos (¿sede caída o de vuelta?)
App: POST /api/avisos (suscribirse) · POST /api/avisos/cancelar
```

**Puesta en marcha (una vez por lab, en `us-east-1`):**
1. **Llaves VAPID** (en el PC, una vez): `npx web-push generate-vapid-keys`. La **pública** va en la variable del repo `VITE_VAPID_PUBLICA` (Settings → Secrets and variables → Actions → **Variables**). La **privada** va solo en la Lambda: nunca en el repo ni en el chat.
2. **Tabla** `induplac-avisos`: partition key `id` (String), on-demand. Guarda los celulares suscritos (`sub#…`) y el último estado de cada sede (`estado#local1`).
3. **Lambda** `induplac-avisos`: Node.js 22.x, rol **LabRole**, *Configuration → General*: timeout **30 s**. Variables de entorno: `VAPID_PUBLICA`, `VAPID_PRIVADA`, `VAPID_CONTACTO` (ej. `mailto:correo@duocuc.cl`). Opcionales: `TABLA_AVISOS`, `TABLA_INTERVALOS`, `MINUTOS_DESCONECTADO` (30). El código lo sube el deploy (`que = lambdas` o `todo`).
4. **Lambda `induplac-api`**: agregar la variable `AVISOS_FUNCION = induplac-avisos`. Sin ella, la API funciona igual, pero no avisa.
5. **EventBridge** → Rules → Create rule: *Schedule*, `rate(5 minutes)`, target la Lambda `induplac-avisos`.
6. **Deploy** con `que = todo`, para que el dashboard incluya la llave pública y las Lambdas su código nuevo.

**Probar:** en la consola de `induplac-avisos` → *Test*, con el evento `{"tipo": "prueba", "local_id": "local1"}`: manda un aviso de prueba a quienes ven Planta. Con `{"tipo": "revisar"}` revisa las sedes en el momento.

**iPhone:** los avisos solo funcionan con la app instalada en la pantalla de inicio (iOS 16.4 o más). La Lambda siempre manda un aviso visible, porque iOS no acepta avisos silenciosos.

### 9. Respaldo diario a otra región (tarea 65)

Si se borra la nube (la cuenta, la región o el Learner Lab), se reconstruye desde una copia diaria guardada en **us-west-2**, la otra región que permite el lab. Es la estrategia **"respaldo y restauración"** de AWS: no se duplica toda la nube (caro), solo se guardan los datos en otra región.

```
EventBridge (1 vez al día) ──► induplac-respaldo ──► S3 en us-west-2: respaldos/AAAA-MM-DD/
                                  · cada tabla DynamoDB (.jsonl.gz) + cómo crearla de nuevo
                                  · usuarios de Cognito (sin contraseñas: Cognito no las entrega)
                                  · activa PITR en las tablas que no lo tengan
restaurar_respaldo.py (PC) ◄── lee el respaldo, crea las tablas, carga los datos y mide el tiempo
```

**Puesta en marcha (una vez por lab):**
1. **S3 → Create bucket** en la región **us-west-2 (Oregon)**. Nombre único, ej. `induplac-respaldo-<iniciales><números>`. Dejar *Block all public access* activado. *Management → Lifecycle rule*: expirar objetos del prefijo `respaldos/` a los **30 días**.
2. **Lambda → Create function** (en **us-east-1**): `induplac-respaldo`, **Python 3.12**, rol **LabRole**. Pegar el contenido de `backend/lambda_respaldo/lambda_function.py` y **Deploy** (después lo actualiza el deploy con `que = lambdas` o `todo`). *Configuration → General*: timeout **5 min**, memoria **512 MB**.
3. Variables de entorno: `BUCKET_RESPALDO` = el bucket del paso 1, `REGION_RESPALDO` = `us-west-2`, `USER_POOL_ID` = el mismo de `induplac-api` (para respaldar usuarios).
4. **Test** con el evento `{}`: debe responder con los registros de cada tabla, y en el bucket aparece `respaldos/<fecha>/` con un `manifiesto.json`. Si en `pitr` dice "activado ahora", la tabla quedó con PITR.
5. **EventBridge → Rules → Create rule → Schedule**: `cron(0 7 * * ? *)` (07:00 UTC = 04:00 en Chile en verano), target `induplac-respaldo`.

**Simulacro (para medir cuánto tarda en volver):** desde el PC, con las credenciales del lab y `pip install boto3`, en `backend/scripts`:
```powershell
python restaurar_respaldo.py --bucket NOMBRE --region-destino us-west-2 --revisar
python restaurar_respaldo.py --bucket NOMBRE --region-destino us-west-2 --sufijo simulacro
```
El primero solo muestra qué hay. El segundo crea las tablas `…-simulacro` en us-west-2, sin tocar las reales, carga los datos y muestra cuánto tardó. Anotar ese tiempo para la defensa. Al terminar, **borrar las tablas `-simulacro`** de us-west-2.

**Recuperación real:** crear la infraestructura de nuevo (`infra/desplegar.sh`, o los pasos 1 a 8 de esta guía) y correr `restaurar_respaldo.py --region-destino us-east-1 --pool <nuevo user pool>`. Con `--pool`, los usuarios se recrean con sus grupos y sede, y una clave temporal que cada uno cambia en su primer login.
### 10. Sesión recordada en el celular (tarea 67)

El dashboard usa el **refresh token** de Cognito para que la sesión siga abierta sin pedir la clave cada hora (casilla "Mantener la sesión iniciada"). Revisar en **Cognito → User pool → App clients → (el cliente del dashboard) → Edit**:
- **Authentication flows:** que estén marcados `ALLOW_USER_PASSWORD_AUTH` (ya se usa) y `ALLOW_REFRESH_TOKEN_AUTH`.
- **Refresh token expiration:** **30 días** (es el valor por defecto). El tope de 7 días para admins lo pone el dashboard.
- **Advanced security / Enable token revocation:** **activado**, para que "Salir" anule el refresh token de ese dispositivo (`RevokeToken`) sin cerrar la sesión en los demás.
- **Refresh token rotation:** **desactivada**. El dashboard renueva con `REFRESH_TOKEN_AUTH`, que no funciona si la rotación está activa.

## Costos y cuidado del crédito
- DynamoDB on-demand, Lambda y HTTP API: centavos para la demo.
- Las credenciales del Learner Lab vencen (~4 h) y el lab se detiene solo; las tablas, la Lambda y la API **quedan**, solo hay que volver a hacer *Start Lab*.
- RDS (`db.t3.micro`) se enciende solo para la demo y para configurar; se cobra por hora mientras está encendido. No se usa NAT Gateway ni VPN.
