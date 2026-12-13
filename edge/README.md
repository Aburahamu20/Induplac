# 🖥️ Edge Gateway — Induplac IoT

Tarea 4 de `docs/EN-CURSO.md` (Abraham). El puente entre el broker MQTT y AWS, y el "colchón" de la planta cuando no hay internet (`docs/modo-offline.md`).

```
ESP32 (Wokwi) --MQTT--> broker EMQX --MQTT--> edge_gateway.py --HTTPS--> AWS (API Gateway + Lambda + DynamoDB)
                                                    |
                                                    +--> SQLite: lecturas crudas, intervalos, alertas
```

## Qué hace (capas)

| Capa | Qué hace | Archivo |
| :--- | :--- | :--- |
| 1 | Se suscribe a `induplac/+/telemetria`, valida rangos y guarda cada lectura en SQLite. Descarta duplicados por `device_id + seq` | `edge_gateway.py`, `db.py` |
| 2 | Cierra intervalos de 15 min (promedios, máximos, consumo de agua) y evalúa **las mismas reglas de alerta que la Lambda** | `reglas.py` |
| 3 | Sincroniza con AWS: healthcheck cada 10 s, 3 fallos = **OFFLINE**; al volver, sube los pendientes en lotes de 50 y vuelve a **ONLINE** | `sincronizacion.py` |
| 4 | API local + dashboard de planta, con login local (con o sin internet). Ver [API local y login de planta](#api-local-y-login-de-planta) | `api_local.py`, `auth_local.py`, `usuarios.py` |

Detalles importantes:
- **Se vuelve a suscribir en cada conexión**: si el broker lo desconecta, recupera la suscripción solo (lección de la prueba del broker).
- **Nada se marca como sincronizado sin respuesta 200 de AWS.**
- El **intervalo en curso** también se sube cada 30 s (upsert): así gerencia ve datos casi en vivo, sin esperar 15 min.
- Las **alertas generadas offline** viajan en el mismo envío (`"alertas": [...]`) y llegan a la nube con `origen = edge`, sin duplicarse.
- **Una o varias sedes por Edge**, según `LOCALES`:
  - En el lab (desde el 18/11) hay **un Edge por sede**, en 2 EC2 que simulan la Raspberry Pi de cada una, instalados con Ansible (`ansible/README.md` §4b).
  - En un PC (solo para desarrollo y pruebas), el Edge puede atender las dos sedes (`LOCALES=local1,local2`). **Nunca a la vez que el de las EC2**: subirían lo mismo dos veces.
- Cada Edge se suscribe **solo** a `induplac/<local>/telemetria` de sus sedes (`config.TOPICS_SUSCRIPCION`).

## Puesta en marcha (Windows)

Desde la carpeta `edge/`:

```powershell
py -m pip install -r requirements.txt
copy .env.example .env
```

Completa en `edge/.env` las claves: `MQTT_CLAVE` (de `edge-local1`), `CLAVE_INGESTA` y, para el simulador, `ESP32_LOCAL1_CLAVE` y `ESP32_LOCAL2_CLAVE`. **`.env` no se sube al repo.**

```powershell
py edge_gateway.py
```

## Probar sin Wokwi

`simular_esp32.py` publica en el broker real lo mismo que mandará el sketch de Wokwi, con los usuarios `esp32-local1/2` y Client IDs propios:

```powershell
py simular_esp32.py            # una lectura cada 5 s por sede
py simular_esp32.py --uv 9.5   # fuerza UV alto en la planta para ver la alerta
```

Cuando el ESP32 de Wokwi esté publicando, se detiene el simulador y el Edge sigue igual.

## Qué se ve en la consola

```
Conectado al broker y suscrito a induplac/+/telemetria
local1: lectura seq=12 · 38.2 kW · UV 6.1
local1: intervalo 2026-10-19T00:15:00Z cerrado (180 lecturas, 37.9 kW prom.)
🚨 ALERTA local1: UV mayor o igual a 8 (valor 9.5, umbral 8.0)
sync: Enlace: 🔴 OFFLINE -> 🟡 SINCRONIZANDO
sync: local1: 3 intervalos sincronizados
sync: Enlace: 🟡 SINCRONIZANDO -> 🟢 ONLINE
```

> Si el Learner Lab está apagado, la API de AWS no responde: el Edge queda en OFFLINE y acumula pendientes. Al hacer *Start Lab*, sincroniza solo.

## Base de datos (`edge.db`)

Se crea sola al arrancar. Tablas de `docs/modo-offline.md` §3.2: `lecturas_crudas` (30 días), `intervalos_15min` y `alertas_local` (con `is_synced`) y `contadores` (horas hombre). Para revisarla se puede usar *DB Browser for SQLite*.

## Recuperación Edge ↔ nube (tarea 66)

El Edge y la nube se respaldan mutuamente:

- **Se rompió el Edge → el Edge nuevo se restaura solo.** Al arrancar, si su base no tiene intervalos de la sede, baja de la nube (`GET /edge/historia`, con la misma clave de ingesta) las **últimas 4 semanas + 1 día** de intervalos y alertas, marcados como ya sincronizados. Así la regla de energía (promedio de 4 semanas) y el dashboard de planta vuelven al tiro, y las **horas hombre continúan** desde el último valor. Si no hay internet, lo reintenta en cada vuelta sin frenar al Edge. No hay que correr nada.
- **Se borró la nube → el Edge le devuelve su historia.** El Edge nunca borra sus intervalos. Una vez restaurada la nube:
  ```bash
  python recuperar.py reenviar --desde 2026-11-01            # todas las sedes de este Edge
  python recuperar.py reenviar --desde 2026-11-01 --local local1
  ```
  Sube como **carga histórica** (`historico: true`): la nube no recalcula alertas viejas ni manda avisos al celular por ellas. Reenviar lo mismo dos veces no duplica nada (upsert).

**Probar en una EC2 del Edge** (ej. `edge-oficinas`, por SSH):
```bash
sudo systemctl stop induplac-edge
sudo -u induplac mv /opt/induplac/repo/edge/edge.db /opt/induplac/repo/edge/edge.db.antes   # "se rompió la base"
sudo systemctl start induplac-edge
sudo journalctl -u induplac-edge -f        # buscar: "historia restaurada desde la nube (N intervalos, M alertas)"
# Reenviar la historia a la nube (idempotente, no duplica):
cd /opt/induplac/repo/edge && sudo -u induplac /opt/induplac/venv/bin/python recuperar.py reenviar --desde 2026-12-01
```

## API local y login de planta

`edge_gateway.py` levanta la API en un hilo (puerto `API_PORT`, por defecto **8080**). Desde cualquier PC de la red de la planta: `http://<ip-de-la-raspberry>:8080`.

- **Mismos endpoints y JSON que la nube** (`docs/api-dashboard.md` §3), leyendo `edge.db`, con `origen: "edge"`. Las tarjetas usan el intervalo en curso, así que se ven casi en vivo.
- **Siempre con login** (§6). La API revisa **permisos y locales en cada petición**: sin el permiso o pidiendo otro local → **403**.
- **Sirve el dashboard** desde `dashboard/dist-planta`. Para generarlo (una vez, o al cambiar el dashboard):

  ```powershell
  cd ..\dashboard
  npm run build:planta
  ```

- **Demo (§5):** para la demo hay que poner **`DEMO=1` en `edge/.env`** y reiniciar el Edge. Sin eso, los botones del panel **🎬 Demo** del dashboard de planta responden **404**. **Nunca en producción.** Con `DEMO=1` se activan:
  - `POST /api/demo/enlace`: corta o restablece la sincronización con AWS, sin tocar la red.
  - `POST /api/demo/inyectar`: mete el valor como si viniera del ESP32 y evalúa las alertas al tiro. Energía y caudal se **promedian** en el intervalo de 15 min, así que una sola lectura no los movería. Por eso se guardan ~9 lecturas con ese valor por cada lectura real del intervalo en curso, y el promedio queda en ~90 % del valor inyectado.
  - **"Posible fuga" solo alerta fuera de horario** (22:00 a 06:00, hora de Chile, o fin de semana), igual que la regla real. Si inyectas un caudal alto en horario laboral, no aparece la alerta: se muestra en la demo de noche o un sábado/domingo. UV y energía alertan a cualquier hora.
- Para probar solo la API, sin broker ni AWS: `py api_local.py`.

### Usuarios (login local)

Usuarios propios del Edge en SQLite (opción 1 del §6.3). Se crean con alias, **nunca con nombre ni RUT**:

```powershell
py usuarios.py crear admin1 --rol administrador --locales local1,local2
py usuarios.py crear jefe1 --rol jefe --locales local1,local2
py usuarios.py crear operario1 --rol operario --locales local1 --agregar ver_historico
py usuarios.py resetear-clave jefe1     # clave olvidada (también desbloquea)
py usuarios.py resetear-mfa jefe1       # celular perdido
py usuarios.py listar
```

| Paso | Qué pasa |
| :--- | :--- |
| 1 | El comando muestra una **clave temporal** una sola vez. Se la entregas al usuario. |
| 2 | En su primer ingreso el dashboard le pide **cambiarla** (mínimo 10 caracteres, distinta a la temporal). |
| 3 | Si tiene algún permiso de modificación (`reconocer_alertas`, …), **registra el MFA** escaneando el QR con Microsoft Authenticator. Aparece como *Induplac Planta*, aparte de la entrada de la nube. |
| 4 | Desde ahí entra con clave (+ código de 6 dígitos si tiene MFA). La sesión dura **8 h**. |

Seguridad: claves con **scrypt**; secreto MFA **cifrado** con la clave de `EDGE_CLAVE_MFA` o, si no está, de `edge/clave_mfa.key` (se crea sola, **no se sube** y **no se debe perder**: sin ella hay que resetear el MFA de todos); token guardado solo como hash; **5 intentos fallidos bloquean la cuenta 15 min**.

> Pendiente: que los usuarios bajen desde RDS al sincronizar. Por ahora se crean en cada Edge con `usuarios.py`.

## Días y HH sin incidentes

Siguen el **calendario real** (`reglas.py`):

- **Días sin incidentes** = hoy (hora de Chile) − `FECHA_INCIDENTE_LOCALn`. Avanzan solos cada día.
- **HH sin incidentes** = HH **estimadas** desde el incidente hasta que se instaló el Edge (días hábiles × `PERSONAL_TURNO_LOCALn` × `HORAS_TURNO`, se calcula una sola vez y queda en SQLite) + HH **medidas** por el Edge (`personal_activo` × tiempo, solo mientras recibe lecturas).
- **Registrar un incidente:** cambiar `FECHA_INCIDENTE_LOCALn` en `.env` y reiniciar el Edge. Días y HH vuelven a cero.
