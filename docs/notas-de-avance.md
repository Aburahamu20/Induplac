# 📝 Notas de Avance — Induplac IoT

> Bitácora de sesiones de trabajo: observaciones, decisiones e ideas en evaluación.  
> Complementa a `docs/CONTEXTO.md`. Lo marcado como **idea** o **propuesta** todavía no es decisión del equipo.  
> Las entradas antiguas se conservan como registro; el estado vigente de cada pendiente está en la entrada más reciente.

---

## 2026-10-07 — Revisión de documentación e ideas de históricos

### 1. Observaciones a la documentación actual (pendientes de corregir)

**Inconsistencias entre documentos**
- [ ] **Autonomía offline:** `CONTEXTO.md` dice "3 a 8 años", el diagrama de `modo-offline.md` dice "> 3 años" y el cálculo da ~8,7 años. Unificar en un solo valor.
- [ ] **Supuesto del cálculo de retención:** 34.560 lecturas/día asume 1 mensaje por local cada 5 s. Dejar explícito el supuesto (¿un JSON con todas las variables por local? ¿varios ESP32 por local?).
- [ ] **NAT Gateway y RDS Multi-AZ** aparecen en el diagrama de `infrastructure/README.md`, pero la sección de costos y el ADR-04 dicen que se evitan (Single-AZ + VPC Endpoints). Alinear el diagrama.

**Problemas técnicos a resolver**
- [ ] **Costo de la VPN Site-to-Site:** AWS cobra por hora cada conexión VPN; 2 sedes 24/7 pueden consumir gran parte de los USD 100 del Learner Lab. Verificar además si Learner Lab permite crear VGW/VPN. Propuesta: VPN como diseño documentado y MVP con HTTPS hacia API Gateway.
- [ ] **VPN vs. API Gateway:** se dice que el Edge sincroniza por la VPN hacia la subred privada, pero la ingesta usa API Gateway (endpoint público). Elegir: API Gateway privado + interface endpoint (con costo) o HTTPS público con TLS. Documentar la elección.
- [ ] **Failover del dashboard:** un dashboard servido desde la nube por HTTPS no puede llamar a `http://192.168.10.10:8000` (mixed content) y sin internet ni siquiera carga. Propuesta: la Raspberry Pi sirve el dashboard en planta; la nube es la vista consolidada (ver sección 3).
- [ ] **Wokwi + broker local:** el ESP32 en Wokwi web sale por `Wokwi-GUEST` y no alcanza un Mosquitto en la LAN sin el gateway privado de Wokwi. Esto inclina la decisión pendiente #3 hacia **HiveMQ Cloud** (o broker público) para la demo.
- [ ] **Dominio `api.induplac.aws`:** `.aws` es un TLD de Amazon, no utilizable. Reemplazar por la URL real de API Gateway o un placeholder.
- [ ] **Normativa:** evaluar mencionar la **Ley 21.719** (nueva ley de protección de datos que reemplaza a la 19.628). Confirmar fecha de entrada en vigencia antes de citarla.
- [ ] **ADR-01 (persistencia políglota) — reforzar argumentos:** el argumento "la telemetría satura una base relacional pequeña" es débil a esta escala (~34.560 lecturas/día en lotes de 50 ≈ 700 inserciones/día). Reemplazar por:
  1. **Costo/disponibilidad en Learner Lab:** DynamoDB on-demand ~USD 0 y siempre encendido; RDS se puede apagar sin cortar la ingesta.
  2. **Lambda + RDS:** cada invocación abre conexiones y agota el límite de una instancia chica (RDS Proxy tiene costo); DynamoDB funciona por API HTTP.
  3. **Separación de responsabilidades:** crudo con vida corta (TTL) vs. agregados como histórico permanente.
  - Alternativa válida a mencionar: solo PostgreSQL (+ TimescaleDB), más simple pero pierde los puntos 1 y 2.

### 2. Ruta de datos y payloads (propuesta)

Ruta: ESP32 → Broker MQTT → Edge (SQLite) → API Gateway + Lambda → DynamoDB (crudo) / RDS (agregados + RBAC) → Dashboard.

- **ESP32 → Broker** (`induplac/localN/telemetria`, JSON ≤ 2 KB). Propuesta Local 1:
  ```json
  { "device_id": "esp32-local-01", "seq": 10452, "ts": 1759874400,
    "energia_kw": 42.7, "agua_m3_acum": 1532.418, "agua_m3h": 3.2,
    "uv_index": 5.4, "produccion_acum": 312, "personal_activo": 18 }
  ```
  Local 2: sin UV ni producción; energía separada en climatización e iluminación.
- **Broker → Edge:** validación de rangos (kW 0–250, m³/h 0–50, UV 0–15); rechazos a log.
- **Edge → AWS:** lote `{ batch_id, local_id, sha256, records[] }` de 50 registros, orden cronológico.
- **Lambda → bases:** DynamoDB recibe cada lectura (deduplicada por id); RDS solo agregados + entidades de gestión.
- **Dashboard:** JSON vía API con JWT (rol define qué local se ve).

Pendientes detectados:
- [ ] **Origen del identificador único:** los docs dicen que el `record_id` lo genera el Edge, pero si el ESP32 reenvía desde su ring buffer tras un reinicio de la Pi, se duplicaría con otro UUID. Propuesta: identificador `device_id + seq` generado en el ESP32.
- [ ] **Hora confiable:** el ESP32 debe sincronizar por NTP al arrancar para que las lecturas del ring buffer tengan `ts` válido.

### 3. Comportamiento online / offline y acceso al dashboard sin internet

- **Online:** la Pi guarda todo en SQLite y sincroniza casi de inmediato (pendientes ≈ 0). Planta lee la Pi; gerencia lee AWS.
- **Offline:** ESP32, broker, Edge y dashboard de planta siguen operando en red local; pendientes crecen en SQLite. Gerencia ve el local como **desconectado con su último dato y hora**.
- **Syncing:** al volver internet, sube lo acumulado en lotes de 50 hasta llegar a 0 pendientes; recién ahí el período del corte aparece completo en la nube.

Propuesta de acceso local (falta en `infrastructure/README.md`):
- [ ] **La Pi sirve el dashboard** (build de React + API local, ej. Nginx en 443) y el dashboard usa rutas relativas (`/api/...`). La nube tiene otra copia del mismo build apuntando a API Gateway.
- [ ] **VLAN de usuarios/operarios** y regla inter-VLAN que permita **solo** HTTPS hacia la Pi, manteniendo aislados los ESP32. Ejemplo (VLAN 30 hipotética):
  ```
  ip access-list extended OPERARIOS_A_EDGE
   permit tcp 192.168.30.0 0.0.0.255 host 192.168.10.10 eq 443
   deny   ip  192.168.30.0 0.0.0.255 192.168.10.0 0.0.0.255
   permit ip  any any
  !
  interface Vlan30
   ip access-group OPERARIOS_A_EDGE in
  ```
- [ ] **DNS local** (`edge.induplac.local` en router/Pi o mDNS) o acceso por IP.
- [ ] **Certificado HTTPS local:** CA interna (Let's Encrypt no renueva sin internet); autofirmado para la demo.
- [ ] **Login sin internet:** con Cognito no se puede iniciar sesión offline. Opciones: validar JWT con llave pública cacheada (sesiones ya abiertas) + login local en la Pi con usuarios/roles cacheados. El mock JWT del MVP lo simplifica.

### 4. Ideas en evaluación — Históricos (estacionadas)

#### Idea A: Comparación histórica por período
- Comparar **día, mes, año y estaciones** (ej.: primavera 2026 vs. primavera 2025).
- **Estaciones meteorológicas, hemisferio sur** (meses completos):
  - Verano: dic–ene–feb (se identifica por el año en que empieza: "Verano 2025-26").
  - Otoño: mar–may · Invierno: jun–ago · Primavera: sep–nov.
- **Tabla calendario `dim_calendario`** en RDS (fecha, año, mes, día de semana, estación, temporada, inicio de estación) para agrupar sin crear tablas extra de métricas.
- **Comparación justa:**
  - "A la misma fecha": comparar solo los primeros N días transcurridos de cada período.
  - Mostrar **promedio diario** además del total.
  - Para días: comparar contra **364 días atrás** (mismo día de la semana).
- **Agregación por variable** (no todo se promedia):
  - Energía: kWh (promedio kW × horas) + peak kW.
  - Agua: delta del contador (máx − mín), cuidando resets; agua nocturna para fugas.
  - UV: máximo, promedio y minutos sobre 6 UVI.
  - Producción: delta/suma. HH: último valor del día.
- **Recalcular días afectados** cuando lleguen datos atrasados tras un período offline (UPSERT por `local + fecha`).
- Agregar por día en zona horaria `America/Santiago` (guardar en UTC).
- **Generador de datos sintéticos con estacionalidad** (~2 años) para que la demo muestre diferencias reales entre estaciones.
- **Replicar `metricas_diarias` en la Raspberry Pi** para que los históricos funcionen también en modo OFFLINE.

#### Idea B: Análisis detallado de años anteriores (menos generalizado)
- **Detalle temporal:** agregados **por hora** de forma permanente → curva de carga típica, comparación por turno, días hábiles vs. fin de semana, consumo fuera de turno.
- **Detalle por origen:** agregados **por dispositivo/área** (máquina, tablero, climatización, iluminación) para identificar de dónde viene una diferencia.
- **Indicadores normalizados:** kWh por unidad producida, m³ por unidad o por persona, minutos sobre umbral y cantidad de alertas por período.
- Implicancia: el crudo en DynamoDB tendría TTL (ej. 90 días), así que el detalle horario por dispositivo debe guardarse en RDS (`metricas_horarias`, ~175 mil filas/año con ~10 sensores).

### 5. Próximo paso
- Definir con el equipo qué sigue: Paso 1 del roadmap (Dashboard React), demo del flujo online/offline o diseño de históricos.

---

## 2026-10-07 (noche) — Documento "Decisiones Cloud" del equipo

Fuente: `Induplac_Decisiones_Cloud` (Castro, Fuentes, González, Murúa, Saavedra). Resumen de lo decidido en clase:

1. **Qué sube a Cloud:** solo datos **agregados y validados** por el Edge, nunca la lectura cruda:
   - Consumo: promedios de electricidad y agua **cada 15 minutos**.
   - Producción: tableros fabricados en el mes y acumulado anual.
   - Seguridad: HH sin incidentes.
   - Ambiental: índice UV del día.
2. **Local vs. backend:** el Edge filtra y guarda (crudo reciente, buffer offline, validación). AWS consolida, compara y decide (histórico, alertas, inventario de dispositivos, usuarios y roles).
3. **Protocolos:** ESP32 → Edge por MQTTS 8883. Edge → AWS por HTTPS/REST a API Gateway **dentro del túnel VPN IPsec**. Dashboard → backend por HTTPS/REST.
4. **Almacenamiento:** SQLite (buffer Edge), DynamoDB (series de tiempo de consumo), RDS PostgreSQL (usuarios, roles, catálogo, umbrales e históricos agregados).
5. **Alertas (Lambda en AWS, por cada dato nuevo):**
   - Electricidad: consumo horario **20 % sobre el promedio de las últimas 4 semanas en el mismo horario**.
   - Agua: consumo diario sobre un umbral definido.
   - UV: **≥ 8**.
   - La alerta se registra en RDS y el dashboard la muestra en rojo. Correo/Telegram queda post-MVP.
6. **Dashboard:** monitor por sede (consumo actual vs. promedio histórico, producción, HH, UV, alertas) + histórico comparando sedes y períodos.
7. **Acceso:** RBAC con roles en RDS y **MFA (Microsoft Authenticator)**. Operario: su sede. Jefe de Mantenimiento/Operaciones: ambas sedes + gestión de alertas. Administrador: todo.
8. **Sin internet:** el Edge sigue leyendo y guardando en SQLite; la pantalla de la sede muestra los **últimos valores conocidos**. Al volver la conexión/VPN sincroniza sin perder ni duplicar.

### Diferencias con lo que dice el repo (a conciliar)

| Tema | Repo (`CONTEXTO.md`, `modo-offline.md`, etc.) | Documento del equipo |
|---|---|---|
| Qué sube a AWS | Cada lectura cruda (5 s) en lotes de 50 | Solo promedios cada 15 min |
| Rol de DynamoDB | Telemetría cruda de alta frecuencia | Series de 15 min (≈ 96 registros/día por variable y local) |
| Umbral UV | Advertencia sobre 6 | Alerta en 8 o más |
| Umbral energía | Fijo: < 45 kW verde, 45–55 amarillo, > 55 rojo | Relativo: +20 % vs. promedio de 4 semanas a la misma hora |
| Dónde se calculan alertas | Edge muestra alarmas en planta en tiempo real | Lambda en AWS |
| Pantalla offline | Datos en tiempo real desde la Pi | Últimos valores conocidos |
| Autenticación | JWT / Cognito; MVP con mock JWT | MFA con Microsoft Authenticator |
| Producción | Placas y molduras vs. meta del turno | Tableros del mes y acumulado anual |
| Roles | Operario / Jefe de Mantenimiento / Admin | Igual, con "Jefe de Mantenimiento/Operaciones" |

### Puntos a revisar cuando se decidan cambios
- [ ] **Alertas sin internet:** si las alertas solo las calcula Lambda, durante un corte la planta no recibe alertas (ej. UV alto). Evaluar umbrales simples también en el Edge.
- [ ] **Idempotencia con agregados:** al subir promedios de 15 min, la llave natural pasa a ser `local + variable + inicio_intervalo` (reemplaza/complementa al `record_id` por lectura).
- [ ] **Cálculo del promedio de 15 min durante un corte:** el Edge debe seguir calculando intervalos offline y subirlos todos al reconectar.
- [ ] **Regla de electricidad relativa:** requiere guardar el histórico horario/15 min (4 semanas mínimo) y definir qué hacer las primeras 4 semanas sin historia (umbral fijo de respaldo).
- [ ] **MFA sin internet:** el TOTP de Microsoft Authenticator funciona offline, pero el servicio que lo valida (Cognito / Entra ID) está en la nube. Definir login local en la Pi.
- [ ] **Argumento de DynamoDB:** con datos cada 15 min el volumen baja mucho; el ADR-01 debe apoyarse en costo/disponibilidad y Lambda sin conexiones, no en volumen.
- [ ] **Históricos (ideas A y B):** los intervalos de 15 min en la nube ya permiten curvas por hora y comparaciones por período; el crudo de 5 s solo vive 30 días en el Edge.
- [ ] **Actualizar `CONTEXTO.md`, `modo-offline.md` y `ciberseguridad.md`** para reflejar estas decisiones una vez conciliadas.

---

## 2026-10-08 — Decisiones del equipo y actualización de la documentación

### Decisiones tomadas
1. **Offline = online en planta:** sin internet el dashboard de planta muestra los datos en tiempo real igual que con conexión. → El Edge sirve el dashboard (ADR-07).
2. **Alertas en los dos niveles:** Edge y Lambda evalúan las mismas reglas, para que haya alertas también offline (ADR-06).
3. **VPN real:** VPN Site-to-Site IPsec operativa. → Ingesta por **API Gateway privada** con VPC Endpoint `execute-api` (ADR-02).
4. **MFA implementado:** autenticación con MFA (Microsoft Authenticator) para administradores y quienes pueden cambiar cosas. → Cognito con MFA TOTP obligatorio para Administrador y Jefe de Mantenimiento/Operaciones; Operario sin MFA (ADR-08).

**Criterio para la VPN:** la factibilidad se revisa más adelante. **Si el Learner Lab no permite levantarla, la VPN se mantiene en el diseño documentado, pero no se demuestra.** En ese caso, para la demo el Edge necesitará una ruta de ingesta alternativa hacia AWS (por ejemplo, API Gateway pública con HTTPS/TLS y credenciales IAM de mínimo privilegio), porque la API privada solo es alcanzable a través del túnel.

### Documentos actualizados (PR #3, mergeado a `main`)
- `docs/CONTEXTO.md`: agregación de 15 min, protocolos por tramo, alertas en dos niveles, umbrales nuevos (UV ≥ 8, energía +20 % con respaldo fijo), producción en tableros, roles y MFA, showcase actualizado.
- `docs/decisiones-tecnicas.md`: ADR-01 con nuevos argumentos; ADR-02 VPN real + API privada; ADR-03 con VLAN de operarios; ADR-04 con `SG-VPCE-API`; nuevos ADR-05 a ADR-08.
- `docs/modo-offline.md`: tablas `lecturas_crudas`, `intervalos_15min`, `alertas_local`; cálculo de capacidad unificado; nuevo ciclo de vida; estados con dashboard local.
- `docs/ciberseguridad.md`: idempotencia por intervalo, VPN + API privada, RBAC con MFA, login local offline, nuevas pruebas de verificación.
- `infrastructure/README.md`: VLAN de operarios con ACL, API privada y pública, sin NAT, RDS Single-AZ, costos de VPN y endpoint.

### Estado de pendientes anteriores
**Resueltos en esta actualización:** autonomía offline unificada · supuesto del cálculo explícito · NAT/Multi-AZ en el diagrama · VPN vs. API Gateway · failover del dashboard · dominio `api.induplac.aws` · ADR-01 · VLAN de operarios, DNS y certificado locales · alertas sin internet · idempotencia con agregados · intervalos durante un corte · regla de energía sin historia · NTP en el ESP32.

**Siguen abiertos:**
- [ ] **Factibilidad de la VPN (se revisa más adelante):** verificar si el Learner Lab permite VPN Site-to-Site y VPC Interface Endpoints. Si no, queda documentada sin demostrarse (ver criterio arriba). Plan B posible: EC2 con strongSwan.
- [ ] **Costo de la VPN:** ~USD 0,05/h por conexión (~USD 72/mes con 2 sedes 24/7). Si se levanta, crearla para pruebas/demo y eliminarla al terminar.
- [ ] **Cognito con MFA en Learner Lab:** verificar disponibilidad.
- [ ] **Acciones permitidas offline (propuesta):** reconocer alertas con login local; umbrales y usuarios solo online con MFA. Validar con el equipo.
- [ ] **Broker MQTT para Wokwi:** HiveMQ Cloud vs. Mosquitto (limitación de `Wokwi-GUEST`).
- [ ] **Identificador por lectura (`device_id + seq`)** entre ESP32 y Edge, para reenvíos desde el ring buffer.
- [ ] **Ley 21.719:** confirmar vigencia antes de citarla.
- [ ] **Ideas de históricos A y B:** siguen estacionadas.

---

## 2026-10-14 — Respuestas del equipo a los pendientes

### Decisiones tomadas
1. **Demo 100 % en Wokwi** (sin hardware físico).
2. **Broker MQTT:** el equipo eligió **HiveMQ Cloud**. Al revisarlo, su plan gratuito permanente (Serverless) fue retirado y hoy solo ofrece una **prueba de 15 días** del plan Starter, que se borra al terminar si no se agrega un medio de pago. **Propuesta:** usar **EMQX Serverless** (gratis, con TLS; ~1 millón de minutos de sesión al mes, suficiente para 2 ESP32 + 2 Edge conectados 24/7 ≈ 173 mil min/mes). *Pendiente de confirmar por el equipo.*
3. **Acciones sin internet: aprobadas** — ver todo y reconocer alertas con login local en el Edge; umbrales y usuarios solo online con MFA.
4. **Umbrales de agua** (valores ficticios de referencia, ver `CONTEXTO.md` §8.2):
   - Local 1 (planta): normal ~10 m³/día · advertencia > 12 · alerta > 14 m³/día · posible fuga > 0,3 m³/h sostenido 1 h de noche o fin de semana.
   - Local 2 (oficinas): normal ~1,5 m³/día · advertencia > 2 · alerta > 2,5 m³/día · posible fuga > 0,05 m³/h sostenido 1 h de noche o fin de semana.
5. **Cognito con MFA se implementa; la VPN queda solo como diseño y no se demuestra.** En la demo, el Edge sincroniza por HTTPS contra una API Gateway pública con credenciales IAM de mínimo privilegio.

### Aclaración importante para la demo
- En el diseño real el broker vive **dentro de la planta** (Mosquitto en la Raspberry Pi). En la simulación va **en la nube** solo porque Wokwi corre en el navegador y no alcanza la red local.
- Por eso, en la demo el **"corte de red"** se simula sobre el **enlace Edge → AWS** (la sincronización), que es el que realmente se cae en una planta.

### Documentos actualizados
`docs/CONTEXTO.md`, `docs/decisiones-tecnicas.md` (ADR-02, ADR-06, ADR-08), `docs/ciberseguridad.md`, `infrastructure/README.md`, `docs/GUIA-EQUIPO.md`.

### Siguen abiertos
- [ ] Confirmar broker: **EMQX Serverless** (propuesto) o prueba de HiveMQ solo para la semana de la demo.
- [ ] Probar en el Learner Lab que **Cognito con MFA** funcione.
- [ ] Actualizar secciones 14 y 15 del `README.md` (todavía muestran el diseño anterior).
- [ ] Identificador por lectura (`device_id + seq`) entre ESP32 y Edge.
- [ ] Ley 21.719: confirmar vigencia antes de citarla.
- [ ] Ideas de históricos A y B: siguen estacionadas.

---

## 2026-10-14 (noche) — Coordinación del trabajo en paralelo

- Nuevo **tablero `docs/EN-CURSO.md`**: antes de empezar una tarea se reserva ahí (nombre, fecha, rama, estado) con commit + push; al terminar se marca lista. Evita que dos personas o dos IA hagan lo mismo.
- Nuevo **`AGENTS.md`** en la raíz con las reglas para cualquier IA (leer CONTEXTO, notas y EN-CURSO; reservar antes de trabajar; registrar al terminar). `CLAUDE.md` y `GEMINI.md` apuntan a él.
- README enlaza al tablero.

---

## 2026-10-14 (noche) — Reglas de Pull Request

- **Todo cambio va por Pull Request**; nadie hace commit directo en `main` (ya lo decía `CONTRIBUTING.md`). Única excepción: reservar o cambiar estados en `docs/EN-CURSO.md`, para que la reserva se vea de inmediato.
- Nueva **plantilla de PR** (`.github/pull_request_template.md`): obliga a dejar escrito qué se cambió, por qué, cómo probarlo y un checklist (reserva, notas, CONTEXTO, sin secretos, aviso al grupo).
- `AGENTS.md`, `CONTRIBUTING.md` y `docs/EN-CURSO.md` actualizados con estas reglas.
- Nota: los commits de documentación del 2026-10-07 al 2026-10-14 se hicieron directo en `main` (salvo PR #3). Desde ahora se respeta el flujo por PR.
- Rama del dashboard renombrada a `feature/dashboard` para seguir la convención de `CONTRIBUTING.md`.

---

## 2026-10-14 (noche) — Broker MQTT definido

- **Decisión:** el broker de la simulación es **EMQX Serverless**. HiveMQ Cloud se descarta porque su plan gratuito permanente fue retirado (solo ofrece prueba de 15 días).
- Configuración acordada: *spend limit* en **0** (solo cuota gratis), un usuario por dispositivo (`esp32-local1`, `esp32-local2`, `edge-local1`, `edge-local2`), puertos **8883** (MQTT/TLS) y **8084** (WebSocket/TLS). Las credenciales **no se suben al repo**; van en `.env`.
- Tarea 2 del tablero reservada para Abraham; tareas 3 y 4 quedan libres para cuando el broker esté listo.
- Actualizados `docs/CONTEXTO.md` y `docs/GUIA-EQUIPO.md`.

---

## 2026-10-14 (noche) — Pauta de la Nota 2

- El profesor envió la pauta de la **Nota 2** (13 entregables) y la clase de **PMI, roles y RACI**. Resumen y borradores en [`docs/pauta-entrega.md`](pauta-entrega.md).
- Ponderación conocida: roles y fortalezas **15 %**; planificación ágil + PMI/Gantt **15 %**.
- Se cargaron las tareas **9 a 18** en `docs/EN-CURSO.md`, todas libres para que cada integrante reserve la suya. Prioridad de hoy: roles (9) y RACI (10).
- Propuesta: como somos 5, agregar el rol **Seguridad y DevOps** a los 4 que sugiere el profe.
- Mayor riesgo: la **demo del prototipo** (el código va recién en la base del dashboard).
- Pendiente: fecha de entrega, asignación de roles y formato del informe.

---

## 2026-10-16 — Contrato de datos del dashboard, login y permisos

- Nuevo **`docs/api-dashboard.md`**: qué le pide el dashboard a la API y qué JSON recibe. Si el Edge (tarea 4) y el backend (tarea 5) lo respetan, el mismo build funciona en planta y en la nube. El dashboard tendrá una fuente simulada y una real, intercambiables por variable de entorno.
- El **nivel** (verde/amarillo/rojo) lo calcula la API, no el dashboard, para no tener una tercera copia de las reglas.
- Cada Raspberry Pi solo ve su propio local; la **vista General** existe solo en la nube.
- **Decisiones (Abraham, pendientes de revisión del equipo):**
  1. **Login obligatorio para ver** el dashboard, con o sin internet.
  2. **Clave temporal** creada por el Administrador y **cambio obligatorio** en el primer login; la clave personal nadie la puede ver (solo hash). Si se olvida, se resetea.
  3. **Permisos por usuario:** el rol es una plantilla y el Administrador ajusta qué puede ver y modificar cada persona.
  4. **MFA obligatorio** para quien tenga cualquier permiso de modificación, también en planta.
- Nuevo **ADR-09**; actualizados `CONTEXTO.md` (§2.2, §4.8, §8.3) y la nota en ADR-08.

### Siguen abiertos (ver `docs/api-dashboard.md` §7)
- [ ] Usuarios del Edge: propios del Edge (propuesta) o caché tras login online.
- [ ] Polling cada 5 s (propuesta) o WebSocket.
- [ ] Nombres de variables en el dashboard (propuesta) o en la API.
- [ ] Local "desconectado" en la nube tras 30 min sin datos (propuesta).

### Hora sincronizada sin internet (ADR-10, propuesta)
- La Raspberry Pi no tiene pila de reloj: tras un corte de luz sin internet arrancaría con la hora mal, y con ella todos los intervalos y alertas.
- **Decisión (Abraham):** módulo **RTC DS3231** en cada Pi + `chrony`; la Pi es el **servidor NTP de la sede** y los ESP32 toman la hora desde ella. Así la planta tiene la hora correcta sin depender de internet.
- Se permite UDP 123 desde la VLAN IoT hacia la Pi. En la demo con Wokwi no aplica.
- Actualizados `CONTEXTO.md` §4.9, `decisiones-tecnicas.md` (ADR-10), `modo-offline.md` §3.1, `ciberseguridad.md` (hardening) y `api-dashboard.md` §2.

## 2026-10-17 (noche) — Backend en AWS funcionando de punta a punta

Abraham y Felipe (tarea 5), con el Learner Lab de Felipe en us-east-1.

### Qué quedó funcionando
- **DynamoDB:** tablas `induplac-intervalos` (`local_id` + `inicio_intervalo`) y `induplac-alertas` (`local_id` + `id`), on-demand.
- **Lambda `induplac-api`** (Python 3.12, `LabRole`): ingesta `POST /intervalos` con clave compartida, reglas de alerta de §8.2 y los endpoints del contrato del dashboard.
- **API Gateway HTTP API** con ruta `ANY /{proxy+}`, stage `$default` con auto-deploy y CORS. `/health` responde `{"ok": true}`.
- **Simulador del Edge** (`backend/scripts/simular_edge.py`): cargó 29 días de historia y manda el intervalo actual cada 20 s.
- **Dashboard de gerencia publicado en S3** (HTTPS), leyendo los datos de AWS con `VITE_FUENTE=api`.

Cadena demostrada: `simulador → API Gateway → Lambda → DynamoDB → Lambda → API Gateway → dashboard en S3`.

### Simplificaciones del MVP (documentadas en `backend/README.md`)
- Alertas en DynamoDB en vez de RDS (RDS cobra por hora).
- Ingesta con clave compartida (`x-induplac-key`) en vez de IAM: el Learner Lab no permite crear usuarios ni roles.
- El dashboard en la nube usa el **login simulado** (`VITE_AUTH=simulada`); la API de consulta aún no valida el token. **Cognito es el siguiente paso** (tarea 6).
- El dashboard en S3 es público (datos ficticios); con Cognito quedará protegido.

### Pendientes
- [ ] Probar Cognito en el Learner Lab y conectar el dashboard (`VITE_AUTH=cognito`).
- [ ] Validar el token de Cognito en la Lambda de consulta.
- [ ] Antes de la demo: Start Lab y probar `/health`; verificar si la API responde con el lab detenido.
- [ ] El Edge real (tarea 4) debe mandar el mismo formato de ingesta que el simulador.

---

## 2026-10-18 — Broker MQTT (EMQX Serverless) creado y probado

- Broker `induplac-broker` en EMQX Serverless (North America / us-east-1), **spend limit 0**. Solo TLS: 8883 (MQTT) y 8084 (WebSocket).
- Cuatro usuarios, uno por dispositivo: `esp32-local1`, `esp32-local2`, `edge-local1`, `edge-local2`. Contraseñas fuera del repo.
- Prueba con MQTTX Web: `esp32-local1` publica en `induplac/local1/telemetria` y `edge-local1` (suscrito a `induplac/#`, QoS 1) lo recibe. ✅
- **Lección 1:** el topic pegado tenía **espacios**: el broker recibía el mensaje pero no calzaba con ninguna suscripción y se perdía sin error. Topics como constantes en el código.
- **Lección 2:** dos clientes con el mismo Client ID se desconectan entre sí y el primero pierde sus suscripciones sin aviso. Cada dispositivo debe tener su propio Client ID.
- Datos de conexión, topics y formato en el nuevo `docs/broker-mqtt.md`. La tarea 3 (Wokwi, Sebastián) queda desbloqueada.

---

## 2026-10-18 — README principal actualizado al diseño vigente (tarea 7)

- §14: Wokwi ya no es "propuesta"; broker EMQX, topics y formato de telemetría vigente (`device_id + seq`).
- §15: arquitectura con intervalos de 15 min, alertas en dos niveles, servicios reales de AWS (API Gateway, Lambda, DynamoDB, S3) y VPN como diseño.
- §8: umbrales de agua definidos y respaldo fijo de energía. §16: login, clave temporal, permisos por usuario y MFA.
- §17, §18, §21, §22 y §25: estructura, tecnologías con su estado, alcance, roadmap y estado actual.

---

## 2026-10-18 (noche) — Roles, RACI y Carta Gantt de Bárbara (tareas 9, 10 y 14)

- Bárbara Saavedra hizo el Excel con roles, tareas por integrante, RACI y Carta Gantt; lo subió Abraham porque ella no sabía cómo hacer el commit.
- Original en `docs/planificacion/Induplac_Roles_Equipo.xlsx` y copia en texto en `docs/roles-raci-gantt.md`.
- Corregido según lo que está en GitHub: responsables de lo ya construido (broker, dashboard, Edge, backend), RACI de 19 a 10 actividades (la pauta pide 6–10), Gantt en dos partes (sprints del MVP S1–S3 desde el 05/10 + implementación PMI S4–S12 hasta la puesta en marcha), términos del Edge alineados con el código, sin RDS y con columna de fortalezas.
- Falta: que cada uno escriba su fortaleza y que Lisandra y Bárbara confirmen sus roles (§5 del documento).

---

## 2026-10-19 — RDS vuelve al MVP con uso puntual

- **Decisión (Abraham):** se implementa **RDS PostgreSQL** (antes había quedado fuera del MVP por costo). Se mantiene **apagado** y se enciende para configurar y para la demo; después, solo cuando haya que hacer configuraciones.
- **Reparto de datos:**
  - **DynamoDB** (sin cambios): intervalos de 15 min y **alertas**. Siempre encendido: la ingesta y las alertas no dependen de RDS.
  - **RDS PostgreSQL:** solo configuración: permisos por usuario (enlazados al `sub` de Cognito), umbrales por local y catálogo de locales y dispositivos.
  - **Cognito:** cuentas, claves temporales y MFA.
- **Cuidados:** AWS reinicia sola una instancia RDS detenida a los **7 días** (apagarla de nuevo); el almacenamiento se cobra aunque esté apagada; sin NAT Gateway.
- Roles, RACI y Gantt actualizados con RDS en el PR #15 (Bárbara).

---

## 2026-10-20 (noche) — Backend en AWS completo: Cognito, RDS y Lambda de configuración

Sesión de Abraham y Felipe en el Learner Lab de Felipe.

**1. Lambda `induplac-api` actualizada**
- Re-deploy con el código de `feature/backend-aws`: la ingesta acepta las **alertas generadas por el Edge** (`origen = edge`, sin duplicar). `/health` OK.

**2. Prueba de punta a punta** ✅
- `simular_esp32.py` → broker EMQX → `edge_gateway.py` (SQLite) → API Gateway → Lambda → DynamoDB.
- El Edge pasó de 🔴 OFFLINE a 🟡 SINCRONIZANDO a 🟢 ONLINE; a las 22:30 cerró el intervalo de 22:15 (134 lecturas por local) y lo sincronizó con `pendientes=0`.
- De noche el UV marca 0,0 (el simulador sigue la hora real); para la demo, inyectar UV alto.

**3. Cognito con MFA** ✅ (tarea 6)
- **Funciona en el Learner Lab.** User pool con app client `induplac-dashboard` (SPA), **sin auto-registro** (solo el administrador crea cuentas).
- MFA solo con **app autenticadora** (TOTP, Microsoft Authenticator); SMS no disponible en el Learner Lab (el aviso de `AccessDenied` de SMS en la consola no afecta).
- Probado con el login administrado de Cognito: `jefe.prueba` (clave temporal → cambio obligatorio) y `admin.prueba` (clave temporal → cambio → **QR de MFA** → código de 6 dígitos). MFA quedó en **Require**.
- **Pendiente:** conectar el dashboard a Cognito (hoy usa su login propio con clave temporal y MFA TOTP). No se hizo antes de la demo para no arriesgar el login.

**4. RDS PostgreSQL** ✅
- `induplac-db`: PostgreSQL 18, `db.t3.micro`, Single-AZ, 20 GB sin autoescalado, **cifrado** (KMS `aws/rds`), sin backups automáticos, base `induplac`.
- Tablas creadas con `backend/scripts/crear_tablas_rds.py`: `locales` (2), `dispositivos` (4), `umbrales` (5, valores de `CONTEXTO.md` §8.2) y `permisos_usuario` (2; los `cognito_sub` son de ejemplo y se reemplazan al integrar Cognito).
- Para crear las tablas desde el PC hubo que abrir temporalmente la regla a `0.0.0.0/0` (la IP de Abraham no funcionó, probablemente por CGNAT del proveedor). **Se cerró apenas terminó.**
- **Security group final:** una sola regla de entrada, PostgreSQL desde el security group de la Lambda. La base solo es alcanzable desde el backend.

**5. Lambda `induplac-config`** ✅ (`backend/lambda_config/`)
- Lambda aparte, **dentro de la VPC**, que lee umbrales y catálogo desde RDS. `induplac-api` no se tocó.
- Ruta `GET /config/{proxy+}` en API Gateway. `GET /config/umbrales` responde `{"fuente": "rds", ...}`.

**6. Wokwi de Sebastián conectado** ✅ (tarea 3, `simulation/wokwi-local1/`)
- Cadena probada: **Wokwi → EMQX → Edge**. Las lecturas de `esp32-local-01` llegan al Edge con energía, agua y UV.
- Con el lab apagado (enlace OFFLINE), el Edge generó **alertas locales con datos de Wokwi**: *posible fuga* (caudal fuera de horario) y *energía sobre 55 kW*. Los intervalos y alertas quedaron en cola (`pendientes=7`) para subir al volver AWS.
- Botones arreglados: el `delay(200)` del debounce bloqueaba `mqttClient.loop()`; ahora es por flanco con `millis()`.
- Wokwi simuló lento por momentos (≈ 1 lectura cada 25 s en vez de 5 s; luego 83 lecturas por intervalo). No afecta: el `ts` viene de NTP.
- El Edge ahora muestra el caudal de agua en el log de cada lectura (rama `feature/edge`).
- **Decisión (Abraham):** los rangos de los potenciómetros se mantienen (0–250 kW, 0–50 m³/h); lo importante para la demo es que se generen las alertas, y se logra con las perillas bajas.

### Siguen abiertos
- [ ] Conectar el dashboard a Cognito y validar el token en la API.
- [ ] Reemplazar los `cognito_sub` de ejemplo por los reales.
- [ ] Que `induplac-api` lea los umbrales desde RDS (con valores por defecto si RDS está apagado).
- [ ] Mergear a `main` las ramas `feature/edge`, `feature/backend-aws` y `feature/dashboard`.
- [ ] Apagar RDS después de la demo del 21/10.

---

## 2026-10-21 (madrugada) — Revisión de la Nota 2 para Bárbara

Abraham pidió que el 21/10 **Bárbara**, en su conversación con Claude, revise lo que falta de la Nota 2 y si sus documentos necesitan actualizarse con lo hecho el 20/10 (PR #16 a #23). Esta lista es el punto de partida.

### Qué cambió desde que Bárbara escribió sus documentos
- **Reparto de datos:** alertas en **DynamoDB**, cuentas y MFA en **Cognito**, **RDS solo configuración** (permisos, umbrales y catálogo). Ya corregido en todos los documentos (PR #17 y #19).
- **Funcionando:** Wokwi → EMQX → Edge → AWS de punta a punta; RDS con sus tablas y Lambda `induplac-config`; Cognito con MFA probado en el Learner Lab. El login del dashboard con Cognito está en el **PR #20** (falta probarlo con Felipe).
- **Pipeline DevOps** (entregable 8) listo: `docs/devops.md` + GitHub Actions con 15 pruebas del Edge (PR #21).
- **Product Owner:** Abraham · **Scrum Master:** Bárbara · **fortalezas** escritas, salvo la de Lisandra (PR #22).
- **README** al día con cómo probar el prototipo y el índice de documentos (PR #23).

### Revisar en sus documentos (sugerencias)
- [ ] `cloud-tecnologias.md`: DynamoDB guarda **intervalos y alertas** (hoy dice solo intervalos); agregar **GitHub Actions** (CI/CD) y la **Lambda `induplac-config`**; marcar **Nginx en el Edge** como diseño (en la demo el dashboard corre en el PC y en S3); ajustar Cognito según el PR #20.
- [ ] `scrum-pmi.md` §1 *Herramientas de seguimiento*: agregar el **CI** (checks automáticos en cada PR). Sigue pendiente si hubo reuniones fijas.
- [ ] `roles-raci-gantt.md` + Excel: agregar la tarea **Pipeline DevOps** (Abraham, Listo, PR #21) en *Tareas por integrante*; ver si la RACI nombra el pipeline (podría ir en la actividad 10); actualizar Cognito cuando se pruebe el PR #20; **fortaleza, rol y tareas de Lisandra** después de hablar con ella.
- [ ] `conclusiones.md`: si Cognito queda conectado hoy, quitar esa limitación y ese siguiente paso; se puede sumar como beneficio que las reglas de alerta se prueban solas en cada PR.

### Lo que falta de la Nota 2
- [ ] **Guion de la demo** (tarea 18): orden, tiempos y quién muestra cada parte. Base: README §20 *Pruebas de demostración*.
- [ ] **PowerPoint** (tarea 17), en el orden de la pauta (`pauta-entrega.md`).
- [ ] **Informe** (tarea 16): confirmar el formato con el profe.
- [ ] **Fortaleza de Lisandra.**

---

## 2026-10-21 (mañana) — Nota 2 al día con lo construido el 20/10 (Bárbara, con Claude)

Se revisó la lista de la madrugada y se actualizaron los documentos de Bárbara (PR #25):
- **Carta Gantt (Excel y texto):** columna *Estado* (planificado vs. cumplido), tarea **3.7 Pipeline DevOps** (Abraham, listo), hito **5.2 MVP funcionando de punta a punta (20/10)**, responsables **Felipe y Abraham** en backend, RDS y Cognito, y Wokwi con Local 1 listo y Local 2 pendiente.
- **RACI:** pipeline DevOps en la actividad 10 y Lambda `induplac-config` en la 5 (las 10 actividades siguen con un R y un solo A).
- **Tareas por integrante:** pipeline y login con Cognito (PR #20) en las de Abraham; Wokwi separado en Local 1 y Local 2.
- **`cloud-tecnologias.md`:** DynamoDB guarda intervalos y alertas, Lambda `induplac-config`, GitHub Actions y Nginx como diseño.
- **`scrum-pmi.md`:** chequeos automáticos (CI) como herramienta de seguimiento.
- **`conclusiones.md`:** beneficio de las pruebas automáticas; limitación de Cognito ajustada al PR #20.

### Sigue pendiente
- [ ] Fortaleza, rol y tareas de **Lisandra** (Bárbara avisa cuando hable con ella).
- [ ] Si hubo **reuniones fijas** (punto de Scrum).
- [ ] **Guion de la demo** (18), **PowerPoint** (17) e **informe** (16, confirmar formato).

---

## 2026-10-21 (mañana) — Dashboard conectado a Cognito

Abraham, con la cuenta del Learner Lab de Felipe.

- **App client `induplac-dashboard`:** se habilitó **ALLOW_USER_PASSWORD_AUTH** (público, sin secreto). Client ID en `dashboard/.env.local` (no se sube al repo).
- **Grupos de Cognito** (permisos del dashboard): `administrador` → Abraham y Felipe · `jefe` → Bárbara y Sebastián · `operario` → Lisandra. Las cuentas son las del equipo, creadas por Felipe con clave temporal.
- **Probado en local y en S3:** clave temporal → cambio obligatorio → QR de MFA en Microsoft Authenticator → dentro como *Administrador*. En los siguientes ingresos pide solo el código de 6 dígitos.
- **Dashboard publicado en S3** con `VITE_AUTH=cognito`: [induplac-dashboard-aslfb.s3.us-east-1.amazonaws.com/index.html](https://induplac-dashboard-aslfb.s3.us-east-1.amazonaws.com/index.html).
- **MFA obligatorio para todos** en Cognito (configuración del user pool). En el login propio del dashboard solo lo llevaban quienes pueden modificar; para la nube queda así.
- **Mensaje de error:** un intento mostró "no tiene habilitado ALLOW_USER_PASSWORD_AUTH" aunque sí lo estaba (al reintentar, entró). El mensaje ahora incluye el texto original de Cognito para saber la causa si se repite.
- *"Sin conexión con la nube"* en el dashboard = el Edge no está enviando datos; se va al prender el Edge.

### Siguen abiertos
- [ ] Validar el token de Cognito en la API (hoy la API de consulta no lo revisa).
- [ ] Umbrales desde RDS en `induplac-api`.
- [ ] Usuario `lisandra.gonzález` tiene tilde: escribirlo igual al iniciar sesión, o crear uno sin tilde.

---

## 2026-10-21 (mediodía) — Aviso de conexión más claro en el dashboard

- **Problema:** el dashboard de la nube decía *"Sin conexión con la nube"* cuando el Edge solo estaba apagado o no mandaba datos, aunque la nube funcionaba bien. Confundía.
- **Ahora el aviso distingue tres casos:**
  - 🔴 **"Sin conexión con el servidor"**: el navegador no llega a la API (sin internet o lab apagado).
  - 🟠 **"Sin datos de Planta desde las 22:30"** (solo en la nube): la API responde, pero una sede no manda datos hace más de 30 min. Desde la nube no se puede saber si el Edge está apagado, sin internet o sin sensores; solo que no llegan datos.
  - 🔴 **"Sin conexión con la nube"** (solo en el dashboard de planta): el Edge no llega a AWS. Ahí sí es exacto.
- Al pasar el mouse por el aviso se ve una explicación.
- No cambia la API ni la Lambda: se usa el `origen` y el `ultimo_dato` que ya entrega `GET /api/estado`.
- Requiere volver a publicar el dashboard en S3 (build + subir `index.html` y `assets`).

---

## 2026-10-21 (mediodía) — Días y HH sin incidentes con el calendario real

- **Antes:** los días sin incidentes eran un número fijo (53) y las HH partían en 0 al instalar el Edge, así que el dashboard mostraba "0 hrs" al lado de "53 días".
- **Ahora (Edge):**
  - **Días** = hoy − fecha del último incidente (`FECHA_INCIDENTE_LOCAL1=2026-08-29`, `..._LOCAL2=2026-06-23`). Avanzan solos.
  - **HH** = estimado antes de instalar el Edge (días hábiles × dotación × turno de 9 h; Planta 18 personas, Oficinas 20) + lo medido con los sensores. Hoy: Planta ≈ 5.994 HH, Oficinas ≈ 15.300 HH, y suben en vivo con el `personal_activo` del ESP32.
  - Si el Edge está apagado, las HH de ese rato no se suman (no se inventan horas no medidas); los días sí avanzan.
  - Nuevo incidente: cambiar la fecha en `.env` y reiniciar el Edge → días y HH a cero.
- 6 pruebas nuevas en `edge/tests/` (21 en total).

---

## 2026-10-29 — API local del Edge y login de planta (tarea 22)

Abraham y Felipe (con Claude). Rama `feature/api-local-edge`.

- **`edge/api_local.py`:** API del dashboard de planta con `http.server` (solo biblioteca estándar). Mismos endpoints y JSON que `induplac-api` (`docs/api-dashboard.md` §3), pero leyendo `edge.db`, con `origen = "edge"`. `/actual` y `/historico` usan también el **intervalo en curso** que le comparte `edge_gateway.py`, así la planta ve datos casi en vivo.
- **Permisos en cada petición:** sin token → 401; sin el permiso (`ver_actual`, `ver_alertas`, `ver_historico`, `reconocer_alertas`) o pidiendo un local que no es suyo → 403. `/estado`, `/locales` y `/alertas` solo devuelven los locales del usuario.
- **Reconocer alertas offline:** la alerta queda `reconocida` y vuelve a `is_synced = 0`, así sube a AWS en la siguiente sincronización (la Lambda ya respeta el estado que manda el Edge).
- **Demo (§5), solo con `DEMO=1`:** `POST /api/demo/enlace` corta o restablece la sincronización con AWS (bandera `cortado` del `Enlace`, sin tocar la red); `POST /api/demo/inyectar` mete el valor como si viniera del ESP32 y evalúa las alertas al tiro. Ambos piden login. Como energía y caudal se promedian, una sola lectura no movía el intervalo (120 lecturas a 40 kW + una a 60 kW = 40,17 kW, sin alerta): ahora se guardan ~9 lecturas por cada lectura real del intervalo en curso, en una sola transacción.
- **Sirve el dashboard:** `dashboard/dist-planta`, con vuelta a `index.html`. Nuevo `npm run build:planta` con `.env.planta` (`VITE_FUENTE=api`, `VITE_API_URL=/api`, `VITE_AUTH=api`).
- **`edge/auth_local.py` (login local, §6.2, opción 1 del §6.3):** usuarios en SQLite; claves con **scrypt**; MFA **TOTP RFC 6238** (Microsoft Authenticator, aparece como *Induplac Planta*), obligatorio para quien tenga permisos de modificación; secreto MFA **cifrado** con una clave maestra que no está en la base (`EDGE_CLAVE_MFA` o `edge/clave_mfa.key`, que no se sube); token de **8 h** guardado como hash; **bloqueo de 15 min tras 5 intentos fallidos**; un código MFA no se puede usar dos veces.
- **`edge/usuarios.py`:** CLI para crear usuario con clave temporal (rol como plantilla + `--agregar` / `--quitar` permisos), resetear clave (también desbloquea), resetear MFA y listar.
- **`edge_gateway.py`** arranca la API en un hilo y le comparte el `Enlace` y el intervalo en curso. Si el puerto está ocupado, el Edge sigue funcionando sin la API.
- **Pruebas:** 38 nuevas en `edge/tests/test_api_local.py` (login completo con MFA, bloqueo, permisos 403, endpoints, demo, archivos del dashboard, vector del RFC 6238). **53 en total**, todas pasan.

### Decisiones tomadas en esta tarea (revisar en el PR)
- El cifrado del secreto MFA usa solo la biblioteca estándar (HMAC-SHA256 en modo contador + HMAC de integridad) para no agregar dependencias a la Raspberry Pi. Si se prefiere AES-GCM, se cambia por `cryptography` sin tocar el resto.
- Bloqueo **temporal** (15 min, `BLOQUEO_MIN`) en vez de permanente: el Administrador igual puede desbloquear antes con `resetear-clave`.
- La demo corta la sincronización de **todo el Edge** (en la demo un solo Edge atiende las dos sedes).

### Siguen abiertos
- [ ] Bajar los usuarios desde RDS al sincronizar (§6.3 opción 1). Hoy se crean en cada Edge con `usuarios.py`, con acceso a la Raspberry Pi.
- [ ] Con la base vacía, el dashboard se queda en *"Cargando datos…"* (la API responde 503 `SIN_DATOS`); podría mostrar un aviso.

---

## 2026-11-02 — Roles por sede en Cognito (tarea 26, Fase 1)

Abraham (con Claude), en el Learner Lab de Felipe. Rama `feature/roles-cognito-sede`.

- **Cognito (consola):** grupos nuevos `admin-general` y `admin-sede`, junto a `jefe` y `operario`. `administrador` queda por ahora para no cortar el acceso.
- **`custom:sede`:** valores legibles `planta`, `oficinas` y `todas` (en vez de `local1`/`local2`, que confundían). En el app client se puede leer pero **no escribir**.
- **Cuentas asignadas:** Abraham y Felipe → `admin-general` + `todas`; Bárbara → `admin-sede` + `planta`; Seba → `admin-sede` + `oficinas`; Lisandra → `operario` + `planta`.
- **Dashboard (`auth/cognito.ts`):** nueva función `rolDesdeToken`. Lee `cognito:groups` y `custom:sede` del IdToken. Orden si hay varios grupos: `admin-general` > `administrador` > `admin-sede` > `jefe` > `operario`. `admin-general` y `administrador` ven ambas sedes; los demás, la de su `custom:sede` (sin importar mayúsculas ni espacios).
- **Cambio de comportamiento:** antes, una cuenta sin grupo entraba como operario y el operario siempre veía Planta. Ahora una cuenta **sin grupo o sin sede válida no entra** y ve un mensaje para pedirle al admin que la revise.
- **Encabezado:** muestra rol y sede, por ejemplo *Admin de sede · Planta*.
- Se borró el usuario de prueba `prueba.lab` (tarea 25).
- **Pruebas:** build y lint sin errores. `rolDesdeToken` se probó con las cuentas del equipo y con casos borde (sin grupo, sin sede, `plantas` mal escrito, mayúsculas).

### Despliegue y prueba (02/11, mañana)
- Se configuraron en GitHub los secretos (credenciales del lab) y las variables `S3_BUCKET`, `VITE_API_URL` y `VITE_COGNITO_CLIENT_ID`, que no estaban creadas. **Deploy #1** (`dashboard`, `cognito`) en ✅.
- Probado en S3 con la cuenta de Abraham y con una cuenta de prueba a la que se le fue cambiando el rol:

| Rol | Encabezado | Qué ve |
|---|---|---|
| `admin-general` + `todas` | Admin general · Ambas sedes | Resumen, Oficinas, Planta y Alertas |
| `admin-sede` + `planta` | Admin de sede · Planta | Solo Planta y Alertas |
| `admin-sede` + `oficinas` | Admin de sede · Oficinas | Solo Oficinas y Alertas (el aviso de enlace también mira solo Oficinas) |
| `operario` + `planta` | Operario · Planta | Solo Planta y Alertas, sin gráficos del histórico |

- Se sacó a Abraham y Felipe de `administrador` y **se borró ese grupo**. Quedan 4 grupos.

### Siguen abiertos
- [ ] Que `induplac-api` también valide grupo y sede en cada petición (Fase 3). Hoy la restricción es solo en la pantalla.
- [ ] Definir con Felipe si el MFA es para todos o solo para jefes y admins.

---

## 2026-11-02 — MFA por rol (tarea 31)

Abraham (con Claude). Rama `feature/mfa-por-rol`.

- **Decisión:** el MFA es **obligatorio para jefes y admins** y **opcional para operarios**. Cognito no permite pedir MFA según el grupo (solo Desactivado / Opcional / Obligatorio para todo el user pool), así que el user pool pasa a **Opcional** y el dashboard pone la obligación.
- **`auth/cognito.ts`:** si el login termina sin un paso de MFA, se consulta `GetUser`. Un jefe o admin sin app autenticadora registrada no entra: se le muestra el QR y el código se confirma con `AssociateSoftwareToken` + `VerifySoftwareToken` + `SetUserMFAPreference`, usando el AccessToken. Quien ya tiene MFA sigue recibiendo el reto normal de Cognito.
- **MFA opcional:** el operario sin MFA ve un botón **Activar MFA** en el encabezado (`components/ActivarMfa.tsx`). La sesión guarda `mfa` (true/false).
- **Orden de despliegue:** primero el dashboard y después Cognito → Opcional. Con el user pool todavía en Obligatorio el cambio no altera nada, porque todos pasan por un reto de MFA.
- **Pruebas:** build y lint sin errores. Login simulado contra Cognito (fetch falso): jefe sin MFA → se le pide registrar; operario sin MFA → entra y puede activarlo; admin con MFA → entra; reto normal de MFA → sin llamadas extra.

### Siguen abiertos
- [ ] Desplegar, cambiar el user pool a Opcional y probar con una cuenta jefe/admin y una operario.
- [ ] En la Fase 3, que la API también exija MFA a jefes y admins antes de modificar datos. Hoy el bloqueo es solo en el dashboard.

---

## 2026-11-02 — Auditoría encadenada y API con login (tarea 27, Fase 2)

Abraham (con Claude), en el lab de Felipe. Rama `feature/auditoria`.

### En la consola de AWS
- **API Gateway:** se creó el authorizer JWT `cognito-jwt` (emisor: el user pool; audience: el client id del dashboard). Antes, **cualquiera podía consultar la API sin iniciar sesión**.
  - Como todo pasaba por un solo `ANY /{proxy+}`, se agregaron dos rutas más específicas: `ANY /api/{proxy+}` **con** el authorizer y `OPTIONS /api/{proxy+}` **sin** él, para la consulta previa de CORS del navegador.
  - `/health` y `/intervalos` (el Edge, con su clave) siguen por `/{proxy+}`.
  - Probado: sin token → 401, con un token falso → 401, OPTIONS → 204, y el dashboard sigue cargando con sesión.
- **DynamoDB:** tabla `induplac-auditoria` (PK `sede`, SK `id`, bajo demanda) con **PITR de 35 días** y **protección contra eliminación**, sin TTL. A `induplac-alertas` también se le activó PITR.

### En el código
- **`backend/lambda_api/auditoria.py`:** cada registro guarda el **hash SHA-256 del anterior** de su sede. Una cabecera por sede (`sede = "cadena"`) guarda el último hash, y registro y cabecera se escriben en **una transacción** condicionada al hash anterior: si dos escriben a la vez, uno reintenta y la cadena no se bifurca. `verificar` detecta registros cambiados, borrados del medio, el primero o el último.
- **`lambda_function.py`:**
  - `perfil()` lee el usuario, el grupo y `custom:sede` de los claims del authorizer, con el mismo criterio que el dashboard.
  - **Reconocer alerta:** solo `admin-general`, `admin-sede` y `jefe`, y solo de su sede (si no, 403). Queda auditado como `alerta.reconocida`.
  - **`GET /api/auditoria`:** admin general ve todo y admin de sede solo la suya. Filtros: fechas (sin zona = hora de Chile), sede, usuario y acción. Responde la `integridad` de cada sede. Contrato en `docs/api-dashboard.md` §3.7.
- **Deploy:** el zip de `induplac-api` ahora incluye `auditoria.py`. **CI:** corre las pruebas de la auditoría.
- **Pruebas:** 11 en `backend/lambda_api/tests/test_auditoria.py`, todas pasan. Además se probaron los permisos del handler con claims simulados: operario → 403, jefe de otra sede → 403, jefe de su sede → 200, admin de sede pidiendo otra sede → 403, fecha inválida → 400.

### Siguen abiertos
- [ ] Desplegar la Lambda (Deploy → `lambdas`) y probar reconocer una alerta y `GET /api/auditoria` con sesión.
- [ ] Auditar más acciones: cambios de umbrales y usuarios (tarea 28) y la auditoría local del Edge (tarea 29).
- [ ] Pantalla de Auditoría en el dashboard, con el aviso "Auditoría alterada" (tarea 30).
- [ ] Las consultas de datos (`/api/estado`, `/actual`, `/historico`) todavía no filtran por la sede del token (Fase 3).
- [ ] Reconocer una alerta todavía **cambia** el registro de la alerta. La idea de §2.3 es que solo agregue (tarea 28).

**Corrección (02/11, mediodía):** en la primera prueba real la alerta se reconoció, pero la auditoría no se guardó. CloudWatch mostró `ValidationException: Attribute name is a reserved keyword; reserved keyword: total`. Los nombres de campo de la transacción ahora van con `#` (`ExpressionAttributeNames`), como ya hacía `guardar_alerta`. Rama `fix/auditoria-palabra-reservada`.

**Segunda corrección (02/11):** con `total` ya arreglado, apareció `ValidationException: Incorrect operand type for operator: ADD, operand type: MAP`. Causa: el cliente de un *resource* de boto3 (`tabla.meta.client`) ya convierte los valores de Python a tipos de DynamoDB, y el código además los convertía a mano (`TypeSerializer`). Quedaban convertidos dos veces, como MAP. Ahora se pasan valores simples. Nueva prueba `tests/test_repo_dynamo.py`: intercepta la petición real que arma boto3, sin enviarla a AWS, y revisa los tipos. El CI instala boto3 para correrla. Rama `fix/auditoria-doble-serializacion`.

---

## 2026-11-02 — API filtrada por sede (tarea 28, parte 1)

Abraham (con Claude). Rama `feature/api-por-sede`.

- Todo `/api/*` revisa el token: sin grupo o sin sede válida → 403.
- `/api/estado`, `/api/locales` y `/api/alertas` devuelven **solo las sedes del usuario**. `/actual`, `/historico` y `/alertas?local_id=` de otra sede → 403.
- `/api/historico` solo para jefes y admins, porque el operario no ve el histórico (igual que en el dashboard).
- Antes, la restricción por sede era solo visual: el dashboard escondía las pestañas, pero la API entregaba los datos de las dos sedes a cualquiera con sesión.
- **Pruebas:** 8 nuevas en `tests/test_permisos.py`, con DynamoDB reemplazado por datos en memoria. **20 en total**, todas pasan.

---

## 2026-11-02 — Usuarios desde la API (tarea 28, parte 2)

Abraham (con Claude). Rama `feature/api-usuarios`.

- **`backend/lambda_api/usuarios.py` (nuevo):** listar, crear, cambiar rol o sede, desactivar (cierra también sus sesiones), activar, resetear la clave y resetear el MFA, con las APIs admin de Cognito. Contrato y reglas en `docs/api-dashboard.md` §6.4.
- **Decisiones (revisar en el PR):**
  - Al crear la cuenta, **Cognito genera la clave temporal y la manda al correo**. Así el admin nunca la ve.
  - Al resetear, la API genera una clave temporal y se la muestra **una vez** al admin, porque con el login actual no hay flujo de "olvidé mi clave".
  - Las cuentas **no se borran, se desactivan**. Así la auditoría siempre apunta a un usuario que existe.
- `USER_POOL_ID` tiene por defecto el user pool del lab. Se puede cambiar con una variable de entorno de la Lambda.
- **Por confirmar en AWS:** que el LabRole de la Lambda pueda usar las APIs admin de Cognito (pendiente desde la tarea 25). Si no puede, la API responde `502 SIN_PERMISO_COGNITO`.
- **Pruebas:** 8 nuevas en `tests/test_usuarios.py` (Cognito falso en memoria) y 1 de rutas en `test_permisos.py`. **29 en total**, todas pasan.

---

## 2026-11-02 — Reconocer alertas con comentario (tarea 28, parte 3)

Abraham (con Claude). Rama `feature/reconocer-comentario`.

- **API:** `POST /api/alertas/{id}/reconocer` acepta un `comentario` opcional (hasta 500 caracteres) y guarda en la alerta `reconocida_por` y `comentario`. Además, **solo se puede reconocer una vez**: si ya estaba reconocida responde `409`, así nadie reescribe quién la reconoció ni lo que escribió. El comentario va también a la auditoría.
- **Dashboard:** el botón *Reconocer alerta* abre un cuadro para escribir el comentario (opcional) y confirmar. Las alertas reconocidas muestran quién las reconoció y su comentario.
- **Pruebas:** 1 nueva en `test_permisos.py`: largo máximo, guarda usuario y comentario, la segunda vez da 409 y una alerta inexistente da 404. **30 en total**, todas pasan. Dashboard: build y lint sin errores.

---

## 2026-11-03 — Umbrales editables y simulación (tarea 28, parte 4)

Abraham (con Claude). Rama `feature/umbrales`.

### Problema encontrado
Los umbrales estaban en RDS, pero `induplac-api`, que genera las alertas, está fuera de la VPC y no llega a RDS: usaba valores escritos fijos en el código. Si alguien cambiaba un umbral en RDS, las alertas no se enteraban.

### Decisión (Abraham, 03/11)
**RDS manda + copia en DynamoDB.** Se editan en RDS vía `induplac-config` y al guardar se copian a la tabla `induplac-umbrales`, que es la que lee `induplac-api`. Si RDS está apagado, las alertas siguen funcionando con la última copia.

### En la consola
- **Punto de enlace Gateway de DynamoDB** `induplac-dynamodb` en la VPC de `induplac-config` (`vpc-06ad0d1e13b2f8e9e`, la predeterminada), con todas sus tablas de enrutamiento. Es gratis. Sin él, la Lambda de la VPC no llega a DynamoDB.
- Tabla `induplac-umbrales` (PK `local_id`, SK `variable`).

### En el código
- **`backend/lambda_api/umbrales.py`:** catálogo de las 5 variables, valores por defecto, validación (la advertencia tiene que ser menor que la alerta, con rangos razonables) y lectura de la copia con un caché de 60 s.
- **`backend/lambda_api/permisos.py`:** `perfil()` y los grupos salieron de `lambda_function.py` para que los use también `induplac-config`.
- **`induplac-api`:**
  - Las reglas de alerta y los niveles de las tarjetas usan la copia. La regla de energía ahora es "X % sobre el promedio de 4 semanas", con X configurable.
  - `GET /api/umbrales` y `POST /api/umbrales/simulacion`: cuántas alertas habría dado un umbral en los últimos N días, comparado con el actual, usando los datos reales de DynamoDB. No necesita RDS.
- **`induplac-config`:**
  - `PUT /config/umbrales/{local}/{variable}` guarda en RDS, copia a DynamoDB y audita.
  - `PUT /config/umbrales` copia todo, solo para el admin general.
  - Los `GET` ahora filtran por la sede del token, y `OPTIONS` responde sin conectarse a RDS.
- **`crear_tablas_rds.py`:** filas nuevas `energia_pct` y `agua_m3h`.
- **Deploy:** el zip de `induplac-config` lleva `auditoria.py`, `permisos.py` y `umbrales.py`. **CI:** corre las pruebas de `induplac-config`.
- **Pruebas:** `test_umbrales.py` (10) y `lambda_config/tests/test_config.py` (5, con un RDS falso). **45 en total**, todas pasan.

### Siguen abiertos
- [ ] Rutas `PUT` y `OPTIONS /config/{proxy+}` en API Gateway, más el authorizer en `GET`/`PUT /config/{proxy+}`.
- [ ] Desplegar, encender RDS y probar: copiar todo, simular y cambiar un umbral.
- [ ] El Edge todavía usa sus propios umbrales fijos: que los descargue al sincronizar (Fase 4).
- [ ] Pantalla de Umbrales en el dashboard (Fase 5).

**Corrección (03/11, madrugada):** `induplac-config` no se conectaba a RDS: `AttributeError: module 'scramp' has no attribute 'make_channel_binding'`. El problema venía de antes de este cambio, del deploy de `lambdas` del 02/11. `requirements.txt` solo fijaba `pg8000==1.31.5`, que pide `scramp>=1.4.5`, y pip instaló la `scramp 1.5.0` nueva, que ya no trae esa función. Ahora se fijan las versiones exactas de todas las dependencias y el CI instala `requirements.txt` y revisa que `scramp` sea compatible. Rama `fix/config-scramp`.

---

## 2026-11-03 — Auditoría local del Edge (tarea 29, Fase 4)

Abraham (con Claude). Rama `feature/auditoria-edge`.

- **`edge/auditoria_local.py` (nuevo):** tabla `auditoria_local` en SQLite con la **misma cadena de hashes** que la nube: mismos campos y mismo formato, para que la nube pueda comprobarlos. Tiene una cadena por Edge, y cada registro dice de qué sede es. Los *triggers* impiden borrar o editar desde la aplicación; si alguien los quita y toca la base, `verificar()` lo detecta.
- **Qué se audita en planta, también sin internet:**
  - Reconocer alertas, ahora con comentario y una sola vez, igual que en la nube.
  - Cuenta bloqueada por claves malas.
  - Crear usuarios, y resetear clave y MFA desde la consola (`usuarios.py`).
- **API local:** `GET /api/auditoria` para quien administra usuarios, con la integridad y los pendientes de subir.
- **Sincronización:** al reconectar, el Edge sube la auditoría a `POST /auditoria/edge` después de los intervalos. La nube la agrega a su cadena con `origen: "edge"` y guarda la hora y el hash originales, más dos marcas:
  - `hash_ok`: el registro no se cambió en la Raspberry.
  - `cadena_ok`: no falta ninguno ni se reinició la base del Edge.

  Si el Edge reintenta, no se duplica.
- Las alertas reconocidas en planta suben con `reconocida_por` y `comentario`.
- **Pruebas:**
  - 8 nuevas en el Edge (`tests/test_auditoria_local.py`). Edge: **61 en total**, todas pasan.
  - 6 nuevas en la nube (`tests/test_auditoria_edge.py`), incluida una que revisa que el Edge y la nube usen los mismos campos del hash. Nube: **46 en total**, todas pasan.

### Siguen abiertos
- [ ] Desplegar `lambdas` y probar de punta a punta con el Edge corriendo: reconocer offline, reconectar y ver el registro en `induplac-auditoria`.
- [ ] Que el Edge descargue los umbrales de la nube al sincronizar (hoy usa los suyos, fijos).

---

## 2026-11-03 — Dashboard: menú lateral y encabezado nuevos (tarea 30, parte 1)

Abraham (con Claude). Rama `feature/dashboard-menu`.

- Se reemplazan las pestañas de arriba por el **menú lateral de los bocetos aprobados** (`components/Menu.tsx` y `components/pantallas.tsx`):
  - **Monitoreo:** Resumen, Planta, Oficinas, Alertas con contador e Histórico.
  - **Gestión:** Umbrales, Usuarios y Auditoría.
  - **Sistema:** Estado de las sedes.

  Cada rol ve solo lo suyo según sus permisos. El admin de sede ve la etiqueta "Sede: Planta/Oficinas" y "Gestión · Planta".
- **Pie del menú:** estado de cada sede ("al día", "subiendo N pendientes" o "sin datos desde dd/mm") y el usuario con su rol y sede, el botón Salir y *Activar MFA* (operarios).
- **Encabezado:** título de la pantalla, sede y fecha, reloj, aviso de enlace y campana de alertas.
- La pantalla elegida queda en la dirección (`#planta`, `#alertas`…), así que al recargar no se pierde. En celular el menú se abre con ☰.
- Histórico, Umbrales, Usuarios, Auditoría y Estado muestran por ahora un aviso "próximamente": se agregan en las partes 2 a 6.
- Se borró `Encabezado.tsx`, que quedó reemplazado.
- **Revisión visual:** capturas con Playwright para admin general, admin de Planta y operario, en escritorio y en celular (390 px), con el menú abierto y cerrado.

---

## 2026-11-03 — Dashboard: pantalla Histórico (tarea 30, parte 2)

Abraham (con Claude). Rama `feature/dashboard-historico`.

- **`components/Historico.tsx` (nuevo):** la pantalla Histórico de los bocetos.
- **Filtros:**
  - **Variable:** energía en kWh o agua en m³.
  - **Período:** día, semana, mes o año, con **selector de fecha**, así se puede ver por ejemplo un día de hace 3 meses.
  - **Comparar con:** el período anterior, el mismo período del año pasado o nada.
  - **Sedes**, si el usuario ve las dos.
- **Tarjetas:** total por sede con el % de cambio contra la comparación, y la hora, el día o el mes de mayor consumo.
- **Gráfico por sede**, cada una con su escala: línea de color de verde (bajo) a rojo (alto) como en los bocetos, y la comparación punteada en azul.
- **Descargar CSV** con lo que muestra la pantalla.
- **Cuidados con los datos:**
  - La energía llega como kW promedio por hora o por día y se convierte a kWh (kW × horas que cubre cada punto).
  - El período en curso llega solo hasta ahora, sin pedir datos del futuro.
  - La comparación cubre el mismo largo que el actual: si el mes va en el día 3, se compara con los 3 primeros días del mes anterior.
  - El último tramo, que todavía no termina, se dibuja punteado y con una nota.
- La "Estación" de los bocetos queda fuera por ahora: necesita al menos un año de datos.
- **Revisión visual:** capturas con datos simulados (admin general en semana y mes; admin de Planta en día y año; celular). Build y lint sin errores.

---

## 2026-11-03 — Dashboard: pantalla Umbrales (tarea 30, parte 3)

Abraham (con Claude). Rama `feature/dashboard-umbrales`.

- **`src/api/admin.ts` (nuevo):** funciones de gestión que solo existen en la nube: umbrales, simulación, guardar y auditoría. Tiene una versión simulada en memoria para `npm run dev`. Las partes de Usuarios y Auditoría la van a reutilizar.
- **`components/Umbrales.tsx` (nuevo):** la pantalla de los bocetos.
  - **Tabla por sede**, con pestañas si el usuario ve las dos. Se editan la advertencia y la alerta, y se valida que la advertencia sea menor que la alerta.
  - **"Cómo está hoy":** barra verde, amarilla y roja con el valor actual, que se mueve al editar.
  - **Último cambio:** quién y cuándo, o "valor por defecto".
  - **Botones:** *Descartar* y *Guardar N cambios*.
  - **Estado de la base de configuración:** si RDS está apagado, se puede ver pero no editar.
  - **"¿Cuántas alertas habrían saltado?":** la simulación con los últimos 30 días, que se recalcula al cambiar un valor.
  - **"Últimos cambios":** sale de la auditoría.
  - **En celular:** una tarjeta por variable en vez de la tabla.
- **Pendiente:** el boceto decía "Guardar pide tu código MFA". Hoy el MFA se pide al entrar, porque es obligatorio para admins, pero no se vuelve a pedir al guardar. Queda como mejora.
- **Revisión visual:** escritorio (ver, editar, simular y guardar) y celular, con datos simulados. Build y lint sin errores.

**Corrección (03/11):** en el Histórico, una semana sin datos mostraba "0 kWh, ▼ 100 % vs. la semana anterior". Ahora muestra "—" y "Sin datos en este período", sin porcentaje, porque no tener datos no es lo mismo que no consumir. Si el período anterior no tiene datos, se avisa en vez de comparar.

**Corrección (03/11, con datos reales):** al ver octubre contra septiembre aparecieron dos errores:
1. **El "+72 % vs. septiembre" era falso.** Septiembre tiene datos solo desde la mitad del mes, y la comparación se alineaba por orden de llegada, no por día. Ahora cada valor se ubica por su posición en el período (hora del día, día desde el inicio o mes del año). El % se calcula **solo con los días que tienen datos en los dos períodos**, y la tarjeta dice cuántos se compararon.
2. **El 21/10 aparecía con 1.189 kWh, inflado.** Ese día tiene datos solo hasta las 13:34, pero el kW promedio del día se multiplicaba por 24. Ahora en día, semana y mes la energía se pide **por hora**: kWh = suma de los kW promedio de cada hora, exacto aunque el día esté incompleto. En el año se pide por día, porque por hora pasaría el máximo de 2.000 puntos de la API. Las horas que cubre cada punto se calculan con la menor separación entre puntos, para que un hueco sin datos no infle el resultado.

**Ajuste (03/11):** con datos reales, entre el 18 y el 21/10 hay pocas horas con datos, mientras que los mismos días de septiembre están completos. Comparar "días con datos" seguía dando un % falso (▼ 66 %). Ahora, cuando los datos vienen por hora, la comparación es **hora con hora**: solo se suman las horas que existen en los dos períodos, y la tarjeta dice cuántas compara. Cuando vienen por día (agua, año), compara día con día.

**Ajustes (03/11):**
- El ícono del calendario se veía oscuro sobre el fondo oscuro. Ahora la página declara `color-scheme: dark`, así los controles del navegador (calendario, listas) usan el tema oscuro.
- Si hay muy pocos datos en común entre los dos períodos, el % no se muestra: se necesita al menos el 25 % de lo que se ve, y como mínimo 24 horas (3 en la vista de un día). En su lugar dice "Muy pocos datos en común para comparar". Con datos reales, octubre contra septiembre tenía 5 horas en común y daba "▲ 127 %".

---

## 2026-11-04 — Dashboard: pantalla Usuarios y permisos (tarea 30, parte 4)

Abraham (con Claude). Rama `feature/dashboard-usuarios`.

- **`src/api/admin.ts`:** se agregan las funciones de usuarios (listar, crear, cambiar rol o sede, desactivar, activar, resetear clave y resetear MFA), que usan las rutas de la API (`docs/api-dashboard.md` §6.4). La versión simulada trae 7 cuentas de ejemplo y filtra igual que la API: un admin de sede ve solo jefes, operarios y admins de su sede.
- **`components/Usuarios.tsx` (nuevo):** la pantalla de los bocetos 01-General-5 y 02-Planta-5.
  - **Arriba:** botón *+ Nuevo usuario* y cuatro tarjetas: cuentas activas, administradores, cuentas que aún no entran (clave temporal pendiente) y desactivadas.
  - **Filtros:** buscador, chips por sede (solo el admin general) y chips por rol, más *Desactivados*.
  - **Lista:** iniciales, rol, sede, estado y lo que puede hacer cada rol (Ver, Reconocer, Histórico, Umbrales, Usuarios, Auditoría). Los permisos salen del rol, no se editan uno por uno.
  - **Detalle:** cambiar rol y sede; *Resetear clave*, que muestra la clave temporal una sola vez; *Resetear MFA*, para quien perdió el celular; y *Desactivar* o *Reactivar*. Las cuentas se desactivan, no se borran, para que la auditoría siga mostrando quién hizo qué.
  - **Nuevo usuario:** usuario, correo, rol y sede. Solo se ofrecen las sedes que calzan con el rol. Un admin de sede solo crea jefes u operarios de su sede.
  - **Reglas visibles:** nadie cambia su propia cuenta desde aquí, y un admin de sede no puede tocar a los admins.
  - **Diferencia con el boceto:** Cognito no entrega el último acceso ni si la cuenta ya activó el MFA, así que se muestra la fecha de creación y si la cuenta ya entró por primera vez.
- **Revisión visual:** admin general y admin de Planta en escritorio, y celular, con datos simulados. Build y lint sin errores.

**Corrección (04/11):** la prueba `test_actual_usa_el_intervalo_en_curso` del Edge fallaba si el CI corría entre las 00:00 y las 01:00 de Chile. La prueba crea un intervalo cerrado "hace 1 hora", que a esa hora cae el día anterior y no suma al agua de hoy. El código estaba bien. Ahora la prueba calcula el valor esperado según la hora real.

---

## 2026-11-04 — Dashboard: letra más grande (tarea 30, ajuste)

Abraham (con Claude). Rama `fix/dashboard-letra`.

- **Por qué:** al equipo le costaba leer las letras del panel.
- **Qué cambió:** la letra base del panel pasó de 16 a 18 px (112,5 %). Tailwind trabaja en `rem`, así que textos, botones, espacios y tarjetas crecen en la misma proporción. El tamaño está en %, para respetar si alguien tiene una letra más grande configurada en su navegador.
- **Textos que no crecían:** los que estaban fijos en px (etiquetas de 10 y 11 px) se pasaron a `rem`. Los gráficos de Chart.js suben de 12 a 14 px.
- **Efecto secundario aceptado:** el menú lateral fijo aparece desde unos 1150 px de ancho en vez de 1024, porque los cortes de pantalla también están en `rem`. Más abajo se abre con ☰.
- **Revisión visual:** Resumen, Usuarios, Umbrales e Histórico en escritorio, y Resumen en celular. Build y lint sin errores.

---

## 2026-11-04 — Dashboard: pantalla Auditoría (tarea 30, parte 5)

Abraham (con Claude). Rama `feature/dashboard-auditoria`.

- **`components/Auditoria.tsx` (nuevo):** la pantalla de quién hizo qué, sobre `GET /api/auditoria` (`docs/api-dashboard.md` §3.7 y §3.7b).
  - **Revisión de la cadena:** si todo está bien, una franja verde dice *"Cadena de registros íntegra"* con cada sede revisada. Si la API marca una sede como `alterada`, aparece un aviso rojo, *"Auditoría alterada"*, con los problemas y un enlace al registro. Ese registro queda marcado en rojo en la lista.
  - **Tarjetas:** registros del período, alertas reconocidas, cambios de umbrales y cambios en cuentas y bloqueos.
  - **Filtros:** período (hoy, 7 días, 30 días o fechas a elección), sede (solo el admin general, incluida *General*), tipo (alertas, umbrales, cuentas, inicios de sesión) y buscador por usuario, cuenta o texto.
  - **Lista en palabras simples:** cada acción se lee como una frase, por ejemplo *"Cambió el umbral de índice UV: alerta 8 → 7 UVI"* o *"Reconoció una alerta crítica de consumo eléctrico (valor 58,4)"*. Cada fila muestra quién, con qué rol, en qué sede, si vino del Edge y si fue sin internet.
  - **Detalle:** fecha completa, quién, sede, sobre qué y desde dónde. También el comentario de la alerta, una tabla antes/después para umbrales y cambios de rol o sede, las revisiones del Edge (`hash_ok` y `cadena_ok`) y el hash del registro y del anterior.
  - **Descargar CSV:** exporta lo filtrado (separado por `;`, con tildes legibles en Excel), útil para el informe.
  - No hay ningún botón para editar ni borrar registros: la API tampoco lo permite.
- **`api/admin.ts`:** la versión simulada trae 12 registros de ejemplo de los últimos días y filtra por fecha, sede, acción, usuario y rol, igual que la API. Para ensayar el aviso rojo en la demo con datos simulados, en la consola del navegador: `localStorage.setItem('induplac-demo-auditoria-alterada', 'local1')` y recargar. Con `removeItem` vuelve a la normalidad.
- **Revisión visual:** admin general (detalle de umbral y de un registro del Edge), admin de Planta con la cadena alterada, y celular. Se probaron los filtros de período: 7 días muestra 11 registros, 30 días 12 y hoy 3. Build y lint sin errores.

**Corrección (04/11, con datos reales):** al desplegar aparecieron dos frases mal armadas:
- *"Copió local1:energia_kw,local1:agua_m3_dia,… umbrales"*: la nube guarda `copiados` como lista y no como número. Ahora dice *"Copió 5 umbrales de RDS a DynamoDB"*, y el detalle muestra cuáles (sede y variable).
- *"Cambió el umbral de índice UV: sin cambios UVI"*: era un guardado sin cambiar valores. Ahora dice *"Guardó el umbral de índice UV sin cambiar los valores (alerta 8 UVI)"*. Además, antes y después se comparan como números, porque la nube puede devolver `"8"` u `8.0` para el mismo valor.

---

## 2026-11-04 — Dashboard: pantalla Estado de las sedes (tarea 30, parte 6)

Abraham (con Claude). Rama `feature/dashboard-estado`. Con esta parte quedan las 7 pantallas de los bocetos en el dashboard.

- **`components/Estado.tsx` (nuevo):** responde "¿está llegando todo bien?" sin entrar a AWS ni a la Raspberry. La ven todos los roles, cada uno solo con sus sedes.
  - **Una tarjeta por sede:**
    - Estado en una palabra (*Al día*, *Subiendo*, *Sin datos* o *Sin nube*) y una explicación en palabras simples. Desde la nube, *Sin datos desde el dd/mm hh:mm*; en el Edge, *Sin conexión con la nube* con los pendientes.
    - Último dato ("hace 5 min", que avanza solo) y alertas activas.
    - En el Edge, también los pendientes por subir y la última subida a la nube.
    - **Datos recibidos en las últimas 24 h:** una barra con 24 casillas, verdes si esa hora tiene datos y grises si no. Sale del histórico por hora de energía y muestra los cortes de un vistazo.
    - **Sensores, último valor:** energía, climatización, iluminación, caudal y UV con su último valor. Los indicadores como tableros u horas hombre no se muestran, porque no son sensores.
  - **Sistema:**
    - Si el servidor responde y en cuántos ms (medido desde el navegador).
    - Dónde corre el panel (nube, Edge o simulación).
    - Si la hora del equipo está desfasada 2 minutos o más respecto del servidor.
    - Para quien edita umbrales en la nube, si RDS está encendido, con el recordatorio de apagarlo.
  - Al pie, una explicación de qué pasa si se corta internet en planta.
- **`App.tsx`:** la pantalla usa el mismo `GET /api/estado` que ya consulta el panel, sin pedirlo dos veces. Se borró `Proximamente`, que ya no se usa.
- **Revisión visual:** admin general con las dos sedes al día; Planta sin internet usando el panel de demo; y operaria de Planta en celular. Build y lint sin errores.

---

## 2026-11-05 — DevSecOps en el CI (tarea 32, Nota 3)

Abraham (con Claude). Rama `feature/devsecops-ci`. Base para la actividad 3.2.2 (pipeline CI/CD con controles de seguridad y ZAP).

- **`ci.yml`, tres trabajos nuevos:**
  - **Dependencias:** `npm audit --audit-level=high` en el dashboard y `pip-audit` en `edge/requirements.txt` y `backend/lambda_config/requirements.txt`. Hoy: 0 vulnerabilidades.
  - **SAST:** Bandit (Python) y Semgrep (`p/python`, `p/typescript`, `p/react`, `p/secrets`). Hoy: Semgrep 0 hallazgos con 261 reglas; Bandit 0 altos y 9 medios, revisados a mano: los `B608` (posible SQL injection) son `IN (?,?,…)` armados solo con marcadores y nombres de tabla fijos, `B310` es `urlopen` a la URL de la API del `.env` y `B104` es el `0.0.0.0` de la API local (a propósito, para la red de planta). No son explotables.
  - **DAST:** ZAP baseline (`ghcr.io/zaproxy/zaproxy:stable`, solo pasivo) contra el build del dashboard con datos simulados, levantado con `vite preview` dentro del runner. Solo corre si el trabajo *Dashboard* pasa. El reporte queda como artefacto `reporte-zap`.
- **Quality gate** en `docs/devops.md` §2 y reglas de ZAP en `.zap/rules.tsv` (FAIL: librería JS vulnerable, cookies inseguras, CORS; WARN: cabeceras y anti-CSRF).
- **Decidido:** las alertas automáticas de severidad media no bloquean, se revisan; lo alto/crítico sí bloquea.
- **Pendiente:**
  - Agregar los 3 checks nuevos a la regla de `main` (*Settings → Branches*).
  - Diseño: cabeceras de seguridad con CloudFront delante de S3 (S3 solo no las pone).

---

## 2026-11-13 — Regla de `main` activa (ruleset `proteger-main`)

Abraham (con Claude). PR #59 mergeado y tarea 32 ✅.

- **Hecho:** ruleset `proteger-main` activo sobre `main`: exige los 6 checks del CI (incluidos Dependencias, SAST y DAST con ZAP), bloquea borrar la rama y el *force push*.
- **Decidido:** bypass solo para *Repository admin*. El resto del equipo ya no puede hacer commits directos a `main`: reservan la tarea en su rama/PR o le piden la reserva a Abraham.
- **Pendiente:** Ansible (actividad 3.3.1) para la Nota 3.

---

## 2026-11-13 — Nota 3: pauta, tareas y reparto en el repo

Abraham (con Claude). Rama `docs/nota-3`.

- **Hecho:** `docs/pauta-mvp.md` con la pauta del profe (correo del 11/11), los 8 criterios con su peso, qué existe y qué falta en cada uno, el reparto sugerido y las fechas. Tareas **33 a 43** nuevas en EN-CURSO (🟢, con responsable sugerido). Cada criterio se entrega en `docs/mvp/`.
- **Cambió la forma de reservar:** `main` está protegida, así que la reserva se hace como primer commit de la rama + PR abierto de inmediato (AGENTS.md, CLAUDE.md, GEMINI.md, CONTRIBUTING.md y EN-CURSO actualizados).
- **Pendiente:** confirmar el reparto en el grupo. Los criterios 5 a 8 valen 60 % de la nota y están por hacer.

---

## 2026-11-14 — README al día (tarea 45) y tarea 21 cerrada

Abraham (con Claude). Rama `docs/readme-al-dia`.

- **README** (estaba al 21/10):
  - Encabezado con el `<div>` de apertura que faltaba, badge de fase "Nota 3" y aviso de la Nota 3.
  - §9 y §10 reescritas: dashboard tipo app con las 7 pantallas, y roles con los 4 grupos de Cognito + sede (antes decía "tres dashboards" y 3 roles).
  - §16 sin la tabla de roles antigua y con DevSecOps.
  - §17 estructura, §18 tecnologías (Cognito, CI/CD, DevSecOps, Ansible), §19 lo hecho después del Sprint 3, §22 roadmap, §24 contribución con `main` protegida y §25 estado actual.
- **CONTEXTO:** §6 y §7 al 14/11.
- **Tarea 21 ✅:** ya estaba hecha dentro de la tarea 28 (PR #42) y probada con datos reales el 04/11.
- **Tarea 44 nueva (Abraham):** que el Edge descargue los umbrales de la nube al sincronizar.
- **Pendiente:** `docs/ciberseguridad.md` todavía describe 3 roles (Operario / Jefe / Administrador); hay que pasarlo a los 4 grupos.

---

## 2026-11-14 — Ágil/Lean y gestión del equipo para la Nota 3 (tareas 37 y 39, Bárbara con Claude)

- **Tarea 37 (criterio 5, 15 %):** `docs/mvp/backlog.md` con el Product Backlog: 21 historias de usuario en 6 épicas, priorizadas con MoSCoW, cada una con criterio de aceptación y evidencia (tarea y PR). Estado al 14/11: 13 listas, 6 en curso o pendientes y 2 fuera de esta etapa. Incluye los 7 sprints de una semana (05/10 a 22/11) y `EN-CURSO.md` presentado como Kanban, con sus columnas, una foto del tablero y los principios Lean aplicados.
- **Tarea 39 (criterio 7, 15 %):** `docs/mvp/gestion-equipo.md` con la lluvia de ideas de la clase del 07/10 (documento *Decisiones Cloud*) y un diagrama de afinidad de 22 ideas en 6 temas, con la decisión que cambió cada tema y su evidencia (las 9 diferencias con el repo, alertas en dos niveles, VPN como diseño, roles por sede, dashboard por rol).
- **Decidido con Bárbara:** después del Sprint 3 las semanas se presentan como sprints de una semana (4 a 7); no se agregan reuniones fijas como ceremonias. El diagrama de afinidad ordena ideas reales del equipo; si el profe pregunta: la lluvia de ideas fue en clase el 07/10 y las ideas se ordenaron por afinidad para decidir.
- **Pendiente:** revisión del equipo del PR #62 y llevar ambos criterios al PowerPoint de la Nota 3 (tarea 17).

## 2026-11-14 (tarde) — Documentación de Bárbara al día (tarea 24, Bárbara con Claude)

Sus documentos no se actualizaban desde el 23/10. Se pusieron al día con lo construido hasta el 14/11:
- **`cloud-tecnologias.md`:** API local del Edge con login de planta y auditoría local; DynamoDB con auditoría, PITR y protección contra borrado; Cognito con 4 grupos y `custom:sede`, MFA por rol; dashboard de 7 pantallas; nueva fila DevSecOps (gitleaks, npm audit / pip-audit, Bandit / Semgrep, ZAP) y `main` protegida.
- **`conclusiones.md`:** beneficios de seguridad y calidad al día; dos limitaciones nuevas (dos listas de usuarios, Cloud vs. Edge, y que el Learner Lab no deja prohibir el borrado desde la consola); siguiente paso 2 cambiado a las tareas 20 y 44 (los umbrales desde RDS ya están).
- **`scrum-pmi.md`:** sprints 4 a 7 y enlace al backlog de la Nota 3; reuniones fijas resueltas (no se nombran ceremonias aparte).
- **`roles-raci-gantt.md`:** tareas de Bárbara de la Nota 3 y nota en la Gantt: las semanas 4 a 7 se usaron para la versión 2 del MVP y la implementación PMI queda como plan hipotético que se ajustará con el roadmap (tarea 38).

### Pendiente
- [ ] El Excel `docs/nota-2/Induplac_Roles_Equipo.xlsx` no se tocó; si se presenta en la Nota 3, actualizarlo igual que el texto.
- [ ] Fortaleza y rol de Lisandra (espera el aviso de Bárbara).

---

## 2026-11-17 — MFA por rol probado (tarea 31 ✅)

Abraham y Felipe. Se crearon cuentas de prueba en Cognito (grupo `jefe` y grupo `operario`, sede `planta`) y se probó el ingreso al dashboard: el MFA funciona según lo esperado (obligatorio para jefe, opcional para operario).

- **Pendiente:** tarea 20 (`/config/*` con el authorizer) y Ansible (tarea 33).

---

## 2026-11-17 — Ansible para el Edge (tarea 33)

Abraham y Felipe (con Claude). Rama `feature/ansible-edge`.

- **Decidido:** el nodo de control es el WSL (Ubuntu) del PC de Abraham. Los nodos son **2 EC2 Ubuntu del Learner Lab** (`edge-planta` y `edge-oficinas`), que simulan la Raspberry de cada sede.
  - Se descartaron una VM de VirtualBox (no arrancó el ISO) y el PC de Felipe (están en casas distintas).
  - El día 25 hay que abrir el lab antes y actualizar las IP del inventario.
- **Hecho:** carpeta `ansible/` con inventario, `group_vars`, el playbook `edge-baseline.yml`, plantillas del `.env` y del servicio, `limpieza.yml` y un README con el paso a paso y las evidencias.
  - Probado contra un Ubuntu 24.04 limpio: 1ª pasada `changed=5`, 2ª pasada `changed=0` (idempotente); la limpieza funciona.
  - Las tareas de systemd se prueban en las EC2.
- **Hecho:** tarea 31 ✅ (MFA probado) y `/config/*` revisado en API Gateway: GET y PUT con `cognito-jwt`, OPTIONS sin authorizer, y sin token responde `401`.
- **Hecho en las EC2 (01:45):** inventario OK, `ansible edge -m ping` con `pong` en las dos, 1ª pasada `changed=9 failed=0` y 2ª pasada **`changed=0`** (idempotente). Capturas en `docs/mvp/img/ansible-*.png` (la del ping recortada para no mostrar las IP públicas).
- **Pendiente:**
  - El 25/11: abrir el lab antes, iniciar las EC2 y actualizar las IP en `inventario.ini` (sin hacer commit).

---

## 2026-11-17 — Token de Cognito en toda la API (tarea 20 ✅)

Abraham y Felipe. En API Gateway, `GET` y `PUT /config/{proxy+}` tienen el authorizer `cognito-jwt` y `OPTIONS` va sin él (por CORS). Sin token, `/config/umbrales` responde `401 Unauthorized`. Felipe probó la pantalla Umbrales con su sesión y guarda bien. Se borraron las cuentas de prueba de la tarea 31.

- **Pendiente:** en la prueba, la advertencia de Energía de Planta quedó en **11 %** (era 10 %). Volverla a 10 % la próxima vez que se encienda RDS.

---

## 2026-11-17 — Guía del equipo al día (tarea 46)

Abraham (con Claude). Rama `docs/guia-equipo-al-dia`. La guía estaba al 14/10.

- **Actualizado:**
  - §1 Roles Scrum; el Edge corre en un PC en la demo.
  - §3 Diccionario con API REST, Git/GitHub, CI y Ansible.
  - §5 Login de planta.
  - §8 Umbrales editables con simulación.
  - §9 Los 4 roles con sede, quién tiene cada rol en el equipo y cómo la API revisa el token.
  - §11 Dashboard de 7 pantallas.
  - §15 Demo con el recorrido que pide la pauta.
  - §16 Hecho y falta al 17/11.
  - §17 Respuestas corregidas (roles y "qué tienen listo") y un bloque de preguntas de la Nota 3.
  - §18 Números nuevos.
  - §19 Enlaces a la Nota 3, DevOps, Ansible, la API y el backlog.
- **Nuevo:**
  - §12 API REST y backend explicados simple (cliente-servidor, verbos, códigos, los 5 pasos del backend y por qué Lambda).
  - §13 DevOps: el pipeline completo con para qué sirve cada etapa, los 6 controles del CI y Ansible.
  - §14 Cómo nos organizamos (Scrum, backlog, Kanban, Lean y gestión del equipo).
- Los datos del backend se revisaron contra `backend/lambda_api/lambda_function.py` (clave `x-induplac-key`, códigos 400/401/403/503).

---

## 2026-11-17 — Regla: README y guía del equipo al día en cada cambio grande

Abraham (con Claude). Tarea 46 ✅ (PR #65 mergeado).

- **Decidido por Abraham:** todo cambio grande o que agregue algo nuevo actualiza, en el mismo PR, el `README.md` (secciones afectadas, roadmap y estado actual) y la `docs/GUIA-EQUIPO.md` (explicado simple y con para qué sirve).
- Quedó en `AGENTS.md` §4 (así lo siguen todas las IA del equipo) y como casilla en la plantilla de PR.

---

## 2026-11-17 — Versiones, Ansible en el pipeline y notas para el PPT (tarea 47)

Abraham (con Claude). Rama `docs/versiones-pipeline`. Lo que pide el PPT de preparación de la Nota 3 y no estaba.

- **`docs/devops.md`:**
  - Diagrama del pipeline con las 8 etapas del PPT y **Ansible** en la etapa *Configurar*.
  - Tabla que responde las 5 preguntas del ejemplo del umbral.
  - Sección de **versiones** con cómo volver a una versión anterior.
- **Versiones con nombre** (*tags* de Git) en 7 hitos reales:
  - `v0.1` (PR #3) · `v0.2` (PR #28, demo del 21/10) · `v0.3` (PR #30) · `v0.4` (PR #42) · `v0.5` (PR #58) · `v0.6` (PR #59) · `v0.7` (PR #64).
  - `v1.0` se crea el 25/11.
  - Los *tags* los creó Abraham desde su WSL el 17/11 (la sesión de la IA no puede publicarlos). Ya están en GitHub.
- **`ansible/README.md`:** cómo volver a una versión (`-e repo_version=v0.6`) y la **reflexión técnica** que pide la actividad 3.3.1.
- **`docs/pauta-mvp.md`:**
  - Estado de los criterios (2, 5 y 7 ✅).
  - Detalles del correo: evolución del MVP en el criterio 1, envío **y** consulta funcionando en el criterio 3, y el diagrama de flujo como herramienta de calidad.
  - Notas para el PPT (que se arma al final), con la diapositiva de cierre de la "idea central".
- **Actividad 3.2.2 (DevSecOps): informe entregado** (lo confirmó Abraham el 17/11).
- **README y guía del equipo** al día con las versiones (regla nueva de `AGENTS.md` §4).

---

## 2026-11-17 — Guion y ensayo de la demo (tarea 18)

- **Nuevo:** [`mvp/guion-demo.md`](mvp/guion-demo.md), el guion de la demo en vivo de la Nota 3 (~6 min). Lo armó Bárbara con Claude.
  - Quién maneja qué, igual que en la demo del 21/10: Wokwi (Sebastián), Edge (Abraham), AWS (Felipe). **Falta confirmarlo en el grupo**, y también quién narra.
  - Lista de "30 minutos antes" y 7 pasos con tiempo, qué se hace, qué se dice y qué se tiene que ver. Recorre todo el flujo de la pauta: Wokwi → MQTT → Edge → API REST (envío y consulta) → Lambda → DynamoDB → alerta → corte de internet → reconexión sin duplicados.
  - Plan B para cada falla, con la regla de no arreglar en vivo más de 30 s. El plan C es la grabación del ensayo.
  - Plan del ensayo del **24/11**: dos pasadas con cronómetro, la segunda grabada, y un plan B ensayado a propósito.
- **Ojo:** la alerta de **posible fuga** no se puede mostrar el 25/11, porque solo alerta entre las 22:00 y las 06:00 o el fin de semana, y la presentación es un miércoles en la tarde. La demo usa **UV** y **sobreconsumo**.
- El pipeline y Ansible quedan **fuera de la demo**, con capturas en las diapositivas del criterio 2. Así la demo no depende de las EC2.
- Los comandos `curl` exactos del paso 3 los deja la **tarea 34** (API REST).
- La tarea 18 queda 🔵 hasta el ensayo; después del 24/11 pasa a ✅.

---

## 2026-11-17 — Excepción acotada para picomatch en el CI (tarea 48)

Abraham (con Claude). Rama `fix/audit-picomatch`.

- **Qué pasó:** el control *Dependencias* empezó a fallar en todos los PR (lo vimos en el PR #69, que solo cambiaba texto) por **GHSA-fc5q-39xc-vjpf**, una vulnerabilidad alta de ReDoS en `picomatch` ≤ 4.0.7. No hay versión corregida, y `npm audit fix --force` proponía bajar Vite de la 8 a la 6.
- **Análisis:** `picomatch` solo viene dentro de Vite (compilación), procesa patrones escritos por el equipo y no va en el dashboard publicado. No es explotable en Induplac. **No fue un ataque.**
- **Decidido por Abraham:** excepción **solo para esa vulnerabilidad**.
  - El paso de npm ahora usa `audit-ci` 7.1.0 con `dashboard/audit-ci.jsonc`, que sigue bloqueando cualquier otra alta o crítica.
  - Queda documentada en `docs/devops.md` (*Excepciones vigentes*) y en la guía del equipo.
- **Pendiente:** cuando salga `picomatch` > 4.0.7, actualizar y borrar la excepción. Rebasar el PR #69 después de mergear este.

---

## 2026-11-17 — Guion de la demo: cuentas definidas (tarea 18)

Abraham (con Claude). Revisión del PR #68 de Bárbara (mergeado): los datos técnicos del guion se revisaron contra el código y están correctos.

- **Decidido por Abraham:** la demo se hace con **su cuenta** (*admin general*, con MFA en su celular). Las cuentas de prueba de la tarea 31 se borraron. Para el paso opcional de roles se puede usar la cuenta de Lisandra (*operaria* de Planta).
- **Ajuste:** en el paso 2 se dice que en la demo el Edge corre en un PC y en la planta real sería una Raspberry Pi.
- **Pendiente:** acordar en el grupo la fecha del ensayo (el guion dice martes 24; en el grupo se habló del lunes 23 para el ensayo y del martes 24 para la grabación). La tarea 18 se cierra después del ensayo.

---

## 2026-11-17 — Plan de pruebas e inspección (tarea 41)

Abraham (con Claude). Rama `docs/plan-de-pruebas`. Criterio 8 de la Nota 3 (herramientas de calidad).

- **Hecho:** `docs/mvp/plan-de-pruebas.md` con:
  - Los niveles de prueba.
  - El criterio de aceptación (el quality gate).
  - Una **matriz de 17 requisitos → 112 pruebas** con su resultado.
  - Las **listas de inspección** manual (al revisar un PR, después de desplegar y antes de la demo).
  - **Cómo se usó en el proyecto:** los falsos positivos de Bandit, la regla de `main`, Ansible con `changed=0`, el bloqueo de `picomatch` y la revisión del guion.
  - Lo que no se automatiza y cómo se cubre.
- **Corrida del 17/11:** 112/112 OK (61 del Edge, 46 de `induplac-api` y 5 de `induplac-config`).
- **README §20, guía del equipo (§16 y §18) y `pauta-mvp.md`** (criterio 8) actualizados.
- **Pendiente del criterio 8:** Ishikawa (tarea 40, Lisandra) y gráfico de control (tarea 42, Seba).

---

## 2026-11-17 — API REST: diagrama cliente-servidor y comandos de la demo (tarea 34)

Abraham (con Claude). Rama `docs/api-rest-demo`. Criterio 3 de la Nota 3.

- **Hecho:** `docs/mvp/api-rest.md` con:
  - El diagrama cliente-servidor (Mermaid): 2 servidores REST (AWS y la API local del Edge) y 3 clientes (Edge, dashboard de gerencia y dashboard de planta).
  - Las operaciones principales con su autenticación y respuesta, y un ejemplo real de `POST /intervalos`.
  - Los **comandos de la demo** (WSL) para `/health`, envío, reenvío sin duplicar, `401` sin token y consulta con token, con las 5 capturas a sacar.
- Revisado contra el código: la clave va en la cabecera `x-induplac-key`; el token es el `IdToken` de Cognito en `Authorization: Bearer`; los campos del registro salen de `edge/reglas.py`.
- **Seguridad:** la clave y el token se piden con `read -s`, nunca quedan en pantalla ni en el repo.
- **Pendiente:** correr la §4 con el lab de Felipe encendido y subir las capturas (`docs/mvp/img/api-*.png`). Ahí se cierra la tarea 34.

---

## 2026-11-18 — API REST: capturas de la demo (tarea 34)

Abraham (con Claude), con el lab de Felipe encendido. Rama `tarea-34-capturas-api`.

- **Hecho:** se corrieron los comandos de [`mvp/api-rest.md`](mvp/api-rest.md) §4 desde WSL. Las 4 respuestas salieron como se esperaba: `/health` OK, `POST` con `recibidos: 1`, `401` sin token y `200` con token (las 8 variables de `local1`). Las capturas están en `docs/mvp/img/api-*.png` y no muestran ni la clave ni el token.
- **Hallazgo:** el intervalo de prueba tiene fecha futura (24/11), así que `GET /actual` lo toma como el último dato y el dashboard muestra 12.4 kW. Se agregó a la guía el paso de borrarlo de DynamoDB al terminar (§4.5).
- **Hecho (Felipe):** capturas de DynamoDB. `Items returned: 1` aunque se envió dos veces, y `recibido_en` con la hora del segundo envío, o sea que el reenvío reemplazó al primero. La segunda captura se recortó para no mostrar el Account ID.
- **Tarea 34 ✅. Criterio 3 ✅.**
- **Hecho:** la advertencia de Energía de Planta volvió a **10 %** (pendiente del 17/11), desde la pantalla Umbrales con RDS encendido.
- **Hecho (Felipe):** se borró de DynamoDB el registro de prueba `local1` + `2026-11-24T06:00:00Z`.

---

## 2026-11-18 — 5 Porqués, Ishikawa y transferencia tecnológica (tareas 36, 38 y 40, Lisandra con Claude)

- **Hecho:** [`mvp/5-porques.md`](mvp/5-porques.md) (criterio 1): 5 Porqués sobre "el consumo anormal se descubre con la boleta". **Causa raíz:** no hay medición continua con reglas automáticas que avisen en el momento a quien debe actuar (la medición existe para pagar, no para operar). Tabla de cómo la solución ataca cada porqué y **línea de tiempo del MVP** (`v0.1` a `v1.0`).
- **Hecho:** [`mvp/ishikawa.md`](mvp/ishikawa.md) + `img/ishikawa.png` (criterio 8): efecto "las alertas no llegan a tiempo a quien debe actuar"; **18 causas** en las 6M, sacadas de problemas reales de la bitácora. **14 con control**, 1 en curso (tarea 44) y 3 abiertas (notificaciones al celular, RTC, credenciales del Learner Lab) que pasan al roadmap.
- **Hecho:** [`mvp/transferencia-tecnologica.md`](mvp/transferencia-tecnologica.md) (criterio 6): 8 etapas (validación → mejora continua) con qué, quién y duración; **~13 semanas hasta la puesta en marcha**, piloto en el Local 1 con 4 semanas de línea base, Gantt con fechas de ejemplo, metas del piloto y riesgos.
- **Propuesta (no decidido):** duraciones, cargos de Induplac y metas del piloto son estimaciones del equipo; revisar en el grupo.
- **Corregido tras la revisión del equipo (18/11):** cadena de los 5 Porqués (el #4 pregunta por qué nunca se instaló un sistema); el #5 se ataca con alertas con responsable + dashboard de operación; "7 versiones (v0.1 a v0.7) y la v1.0"; transferencia en ~13 semanas (solo lo secuencial); "Local 2 (Oficinas)"; Ley 19.628 modificada por la Ley 21.719 (hoy rige desde el 01/12/2026; el Congreso ya aprobó postergarla al 15/10/2027 y falta su publicación; actualizado por Abraham con Claude al subir el PR).

- **Merge (18/11):** Abraham aprobó el [PR #75](https://github.com/Aburahamu20/Induplac/pull/75) con los 6 checks del CI en verde. Las tareas 36, 38 y 40 quedan ✅. **Pendiente:** que el grupo revise las duraciones, los cargos y las metas de la transferencia, que son una propuesta.

---

## 2026-11-18 — Backend: borrador de la explicación (tarea 35)

Abraham (con Claude), para que Felipe lo revise y lo presente. Rama `tarea-35-backend`. Criterio 4 de la Nota 3.

- **Hecho:** [`mvp/backend.md`](mvp/backend.md) explica el recorrido de un dato en 5 pasos (recibe → valida → procesa → almacena → entrega), cada uno con su captura de la demo de la API. Incluye:
  - Una tabla de por qué Lambda y no Flask/FastAPI en una EC2, con sus costos y cómo se resolvieron.
  - El backend local del Edge.
  - Las pruebas y las posibles preguntas del profe.
  - Está escrito a partir del código de `backend/lambda_api/` y `backend/lambda_config/`. No se configuró nada nuevo.
- **Pendiente:** Felipe lo revisa (corrige lo que no le cuadre) y lo ensaya para el 25/11. Plazo: jueves 19.

---

## 2026-11-18 — Carpeta de evidencias (tarea 43)

Abraham (con Claude). Rama `tarea-43-evidencias`. Entregables de la Nota 3.

- **Hecho:** [`mvp/evidencias.md`](mvp/evidencias.md) es el índice de evidencias por criterio. Muestra lo que ya hay (Ansible, API, 5 Porqués, Ishikawa, backlog, transferencia, plan de pruebas) y marca lo que falta con el nombre de quién lo saca.
- **Hecho:** se guardó en el repo el reporte de ZAP del CI de `main` del 18/11 (`mvp/evidencias/reporte-zap.html` y `.json`), porque el artefacto de GitHub vence a los 90 días.
  - Resultado: 0 altos, 2 medios, 5 bajos y 2 informativos. Todos son cabeceras de seguridad que el servidor de prueba no envía, algo ya anotado en `devops.md` (en producción se resuelve con CloudFront). Las reglas que bloquean salieron limpias.
- **Decidido:** la grabación del ensayo del 24/11 sirve como entregable y como respaldo si la demo falla en vivo. El video no se sube al repo, solo su link.
- **Pendiente:**
  - Abraham: captura de los 6 checks del CI y las 6 capturas del dashboard (`demo-1` a `demo-6`) más la del modo offline (`demo-8`).
  - Seba: Wokwi (`demo-7`) y el gráfico de control (42).
  - Todos: grabación (24/11).

---

## 2026-11-18 — Wokwi de Oficinas (tarea 23)

Abraham (con Claude). Rama `tarea-23-wokwi-oficinas`. Abraham pasó los 3 archivos del Wokwi de la Planta para hacer el de Oficinas.

- **Hecho:** `simulation/wokwi-local2/` con `sketch.ino`, `diagram.json`, `libraries.txt` y su README. Se tomó el prototipo de la Planta de Sebastián y se ajustó a la sede:
  - Usuario `esp32-local2`, Client ID `esp32-local-02-xxxx` y topic `induplac/local2/telemetria`.
  - Energía con 2 perillas: climatización (0–60 kW) e iluminación (0–20 kW). El total es la suma, que es el mismo JSON que `simular_esp32.py` manda para `local2`.
  - Agua de 0 a 1 m³/h, con 2 decimales, porque la fuga de Oficinas es 0,05 m³/h.
  - Sin UV ni producción. Botón de personal 20 ↔ 0.
  - Alertas locales: energía sobre el 120 % del promedio y posible fuga fuera de horario.
- **Probado:** el JSON pasa `reglas.validar` del Edge, incluso con todas las perillas al máximo. **Falta** correrlo en Wokwi, porque necesita la clave de `esp32-local2`.
- **Seguridad:** el `sketch.ino` de la Planta que se pasó por chat tenía la contraseña real de `esp32-local1`. En el repo sigue con `"CLAVE"`, y el de Oficinas también. Se recomienda cambiar esa contraseña en EMQX porque es débil y ya circuló.
- **Probado en Wokwi (21:10):** las dos sedes conectan a EMQX a la vez y publican. La pantalla OLED de Oficinas muestra bien los valores, y la alerta local de energía salta con el total sobre el 120 % del promedio.
- **Corregido (en los 2 sketches):** la línea `[MQTT] seq=…` del Serial Monitor mostraba los números corridos (`ts=0 energia=0.0` y cada valor en el campo siguiente). `ts` es `time_t` de 64 bits y se imprimía con `%lu`, que lee 32. Ahora se imprime con `(long)r.ts` y `%ld`. Era solo el texto del monitor: el JSON que se envía ya usaba `(long)r.ts` y estaba bien.
- **Pendiente:** el dashboard de la nube dice *"sin datos desde el 21/10"*, así que hay que levantar el Edge (`py edge_gateway.py`) con el lab encendido para ver Wokwi → dashboard. Faltan las capturas `demo-7` y `demo-7b`, sin la contraseña a la vista.

---

## 2026-11-18 — Edge corriendo en las EC2 del lab (opción B)

Abraham (con Claude). Rama `tarea-33b-edge-en-ec2`. Decisión de Abraham: **todo debe funcionar en el lab**, sin depender de su PC.

- **Decidido:** cada EC2 es el Edge de su sede, corriendo como servicio `induplac-edge`, como sería una Raspberry Pi en cada sede. El Edge del PC queda solo como respaldo y nunca corre a la vez que el de la EC2.
- **Hecho (Ansible):** el playbook ya instalaba el servicio, pero usaba `edge-local1` en las dos sedes. Ahora cada EC2 usa su propio usuario del broker:
  - `mqtt_usuario: edge-{{ local_id }}`.
  - `secretos.yml` tiene una clave por sede (`mqtt_claves.local1` / `local2`).
  - Se probó el render del `.env` de las dos sedes, con y sin claves, y el `--syntax-check`.
- **Pendiente:** con el lab encendido, poner las IP en el inventario, completar `secretos.yml` y correr el playbook. Después, actualizar el guion de la demo y la guía, porque el Edge ya no está en el PC.

---

## 2026-11-18 — Edge en las EC2: funcionando + topic por sede

Abraham (con Claude). Rama `edge-topic-por-sede`.

- **Hecho (Abraham, 22:55):** `ansible-playbook edge-baseline.yml -e @secretos.yml` dejó el servicio corriendo en las dos sedes (`failed=0`). A las 23:27, `journalctl` mostró `local1: lectura …` en `edge-planta` y `local2: lectura …` en `edge-oficinas`, recibiendo de los dos Wokwi. El Edge ya no depende del PC.
- **Problema encontrado:** cada Edge se suscribía a `induplac/+/telemetria`, recibía también la otra sede y la descartaba con `WARNING Topic ignorado`.
- **Arreglado:** ahora cada Edge se suscribe solo a los topics de sus `LOCALES` (`config.TOPICS_SUSCRIPCION`). En el PC, con las dos sedes, se suscribe a las dos, igual que antes. Las 61 pruebas del Edge siguen OK.
- **Hecho (23:34):** se volvió a correr el playbook (versión `e0c1455`). Cada Edge dice `suscrito a induplac/localN/telemetria` y a las 23:38 recibe `local1` (Planta) y `local2` (Oficinas) sin avisos. Capturas `ansible-5` y `ansible-6` en la carpeta de evidencias.
- **Ojo:** los datos llegan solo mientras los Wokwi están en Play en el navegador. Las EC2 siguen prendidas mientras dure la sesión del lab.
- **Pendiente:**
  - Decidir cómo se hace la parte del Edge en la demo (panel 🎬 Demo, dashboard de planta y modo offline), porque el guion la describe en el PC.

---

## 2026-11-18 — La demo usa el Edge de la EC2 (no el PC)

Abraham (con Claude). Rama `edge-demo-en-ec2`. **Decisión de Abraham: el Edge no corre en su PC, corre en la EC2**, también durante la demo.

- **Hecho (Ansible):**
  - `edge_demo` (por defecto `false`) prende el panel 🎬 Demo con `-e edge_demo=true`.
  - `edge_dashboard` compila el dashboard de planta en WSL (`npm run build:planta`) y lo copia a cada EC2. El build se probó en el entorno de Claude.
  - El resumen de cada sede avisa si el panel Demo está encendido.
- **Hecho (acceso sin abrir puertos):** el dashboard de planta se ve por **túnel SSH** (`ssh -L 8080:localhost:8080`) en `http://localhost:8080`, y la consola del Edge con `journalctl -f`. Comandos en `ansible/README.md` §4c.
- **Hecho (guion):** se actualizaron la lista de "30 minutos antes", el paso 2 y el plan B.
- **Pendiente (Abraham, con el lab encendido):**
  - Correr el playbook con `-e edge_dashboard=true` (necesita Node en WSL).
  - Crear la cuenta del login de planta en la EC2 y registrar el MFA.
  - Probar el túnel.


---

## 2026-11-19 — PRINCE2 aplicado a Induplac (tarea 49)

Abraham (con Claude). Rama `docs/tarea-49-prince2`, [PR #85](https://github.com/Aburahamu20/Induplac/pull/85). En la clase 3.4.1 (*Asegurando la calidad*, 18/11) el profe pidió **enfocarse en PRINCE2** para la Nota 3.

- **Hecho:** [`mvp/prince2.md`](mvp/prince2.md), con:
  - Una explicación simple para el equipo.
  - Los 7 principios, cada uno con evidencia del repo.
  - Las excepciones reales: broker, RDS, Edge en EC2 y VPN.
  - Los 7 procesos mapeados a lo que hicimos y nuestras 4 etapas.
  - Los roles PRINCE2 ↔ el equipo.
  - El **tema Calidad**, que une el plan de pruebas, el Ishikawa, el CI y el gráfico de control en un solo sistema.
  - Lo que no aplicamos completo y 2 diapositivas con preguntas probables.
- **Decidido:** PRINCE2 va en el **criterio 8** (calidad), al inicio de esa sección del PPT, y se menciona en el criterio 5 como **PRINCE2 Agile** (Scrum para construir, PRINCE2 para controlar). Se agregó a [`pauta-mvp.md`](pauta-mvp.md), la [guía del equipo](GUIA-EQUIPO.md) §14 y §17 y el README.
- **Ojo:** el PPT de la clase usa los nombres de la 6.ª edición ("temas"). La 7.ª edición (2023) los llama "prácticas" y agrega *Personas*; queda anotado por si el profe pregunta.
- **Pendiente:** que el equipo revise el reparto de roles PRINCE2 (§5), y que Bárbara agregue las 2 diapositivas al PowerPoint (tarea 17).

---

## 2026-11-22 — Gráfico de control con datos simulados de consumo (tarea 42)

Sebastián Fuentes (con Claude). Rama `docs/tarea-42-grafico-control`.

- **Hecho:** [`mvp/grafico-control.md`](mvp/grafico-control.md) + [`mvp/img/grafico-control.png`](mvp/img/grafico-control.png).
  - **25 lecturas ficticias** de energía de la Planta (`local1`), generadas con la misma lógica que `edge/simular_esp32.py` para turno de día (base 38 kW ± 8 %).
  - **Dos picos a propósito** (lectura 8 = 48.72 kW, lectura 19 = 47.95 kW) que representan arranque simultáneo de equipos de alto consumo.
  - **Análisis Fase I de SPC:** límites calculados con las 23 lecturas normales. x̄ = 37.56 kW · σ = 1.81 kW · UCL = 42.99 kW · LCL = 32.13 kW. Los dos picos quedan fuera del UCL (+29.7 % y +27.7 % sobre la media).
  - **Conexión con la alerta del Edge:** el umbral operacional del +20 % queda en 45.07 kW; ambos picos lo superan. El UCL estadístico y la regla del Edge son consistentes: lo que el SPC marca como causa asignable también dispara la alerta en Induplac.
  - Datos y documento con el mismo estilo que `ishikawa.md`: qué es, cómo lo hicimos, qué muestra, conexión con la alerta y apartado "Para la presentación".
- **Decidido:** todos los datos son ficticios (Ley 19.628). El gráfico va en el criterio 8 del PPT, como tercera herramienta de calidad (después de PRINCE2 e Ishikawa).
- **Pendiente:** que Bárbara agregue la diapositiva al PowerPoint (tarea 17).

---

## 2026-11-23 — Criterios de la pauta al 100 % (gráfico de control y backend en `main`)

Abraham (con Claude).

- **Hecho:** PR #88 (gráfico de control, Sebastián). Antes de aceptarlo, Abraham lo revisó y pidió 5 cambios por WhatsApp:
  - Corregir el umbral fijo: 45 kW es advertencia y 55 kW es alerta.
  - Arreglar el texto que se superponía en la imagen.
  - Agregar la tabla de las 25 lecturas (`seed=42`).
  - Cambiar "habría alertado".
  - Dejar la tarea en ✅.
  Los cálculos se verificaron con la tabla: x̄ 37,56 · σ 1,81 · UCL 42,99 · LCL 32,13, con las lecturas 8 y 19 fuera de control.
- **Hecho:** PR #74 (backend). Se resolvió el conflicto con `pauta-mvp.md` y se actualizó §5: el Edge ahora corre en una EC2 por sede, no en un PC. Se volvieron a correr las pruebas: 46 de la Lambda de la API y 5 de la de configuración, todas OK.
- **Estado:** los 8 criterios de la pauta tienen su evidencia en `main`.
- **Ojo (PRINCE2):** ninguno de los dos PRs quedó con una aprobación registrada en GitHub. La revisión del #88 se hizo por WhatsApp.
- **Pendiente:**
  - Felipe ensaya el backend.
  - Ensayo de la demo, PPT y grabación (24/11).


## 2026-11-24 — PRINCE2: roles confirmados y ejecutivo = gerencia de Induplac (tarea 51)

Abraham (con Claude). Rama `docs/tarea-51-prince2-junta`, [PR #90](https://github.com/Aburahamu20/Induplac/pull/90).

- **Decidido (equipo, WhatsApp 24/11):** todos están de acuerdo con su rol PRINCE2 (§5 de [`mvp/prince2.md`](mvp/prince2.md)), y el **ejecutivo de la junta es la gerencia de Induplac**, que aprueba las etapas del proyecto. En el ramo, cada etapa se le presenta en la Nota correspondiente.
- **Hecho:** `prince2.md` (§1, §2, §3, §5, §6, §7, §8 y una pregunta nueva) y la [guía del equipo](GUIA-EQUIPO.md) §14 al día. En el PPT de Canva, la lámina 12 quedó igual al documento (jefes de equipo y junta).
- **Pendiente:** la revisión de PRs. El documento dice que cada PR lo revisa otro integrante, pero los PRs recientes (#74, #85, #86, #88, #89) no tienen una aprobación registrada en GitHub, y la regla `proteger-main` solo exige los 6 checks del CI. Propuesta: que otro integrante apruebe en GitHub antes de cada merge, empezando por este PR.

## 2026-11-24 — PPT: PRINCE2 corregido, lámina de sistema de calidad y ensayo por separado

Abraham (con Claude). Rama `docs/tarea-51-cierre`, [PR #91](https://github.com/Aburahamu20/Induplac/pull/91).

- **PPT (Canva, ahora 19 láminas):** la 13 decía "Calidad con CI", que no es un principio de PRINCE2. Ahora muestra 4 de los 7 principios con su nombre real (justificación continua, por etapas, roles definidos, foco en productos) y la columna derecha se llama "Gestión por excepción". Las notas del orador nombran los otros dos (aprender de la experiencia, adaptar al entorno).
- **Lámina nueva 14 "PRINCE2: nuestro sistema de calidad":** planificar (plan de pruebas) → controlar (CI, Ishikawa, gráfico de control) → asegurar (revisión de PR, main protegida) → registrar (Actions, EN-CURSO, notas de avance). Presenta Abraham, 45 s, y da paso al Ishikawa.
- **`pauta-mvp.md`:** el criterio 8 ya no dice que falta el gráfico de control (está listo desde el PR #88).
- **Ensayo (tarea 18):** no hubo tiempo de juntarse el 24/11. Cada uno ensaya su parte solo y avisa cuánto dura; Abraham graba la demo como respaldo; pasada corta 30 min antes de la clase.

---

## 2026-11-24 — PPT de la Nota 3 revisado y backlog al día (tarea 17)

Bárbara (con Claude). Rama `docs/tarea-17-ppt-canva`, [PR #92](https://github.com/Aburahamu20/Induplac/pull/92).

- **Revisado:** el PPT del equipo en Canva ("Induplac IoT Nota 3", 19 láminas). Cubre los 8 criterios, la demo y el cierre. Cada lámina trae notas con quién presenta y cuánto tiempo. Reemplaza al borrador de Claude Slides, que solo tenía la portada.
- **Hecho:**
  - **Lámina 10** (Ágil): el backlog pasó de 13 listas y 6 en curso o pendientes a **16 listas y 3 en curso**, con las notas al día. HU-08 (token en la API, tarea 20), HU-17 (Ansible, tarea 33) y HU-18 (MFA por rol, tarea 31) quedaron listas.
  - [`mvp/backlog.md`](mvp/backlog.md) con el mismo estado al 24/11.
  - La tarea 17 del tablero apunta al PPT de Canva.
  - La [guía del equipo](GUIA-EQUIPO.md) §16 tiene al día lo que falta.
- **Para el ensayo de hoy:**
  - Según las notas, la presentación dura unos **25 min** (el mínimo es 15): cronometrarla.
  - **Orden:** la transferencia (criterio 6) está en la lámina 18, después de calidad (criterio 8). La pauta pide los criterios en orden. Queda como decisión del equipo, porque moverla cambia quién habla después de quién.
- **Pendiente:** el ensayo y la grabación (tareas 18 y 43). Después, la tarea 17 pasa a ✅.

## 2026-11-25 — PPT acortado a 14 láminas y reparto parejo (tarea 17)

Abraham (con Claude). Mismo PR #92.

- **Pedido:** Bárbara dijo que 19 láminas era mucho y el profe pidió no arrastrar contenido de la Nota 2.
- **Hecho en Canva:** quedan 14 láminas (~19 min con la demo de 5 min). Pasan al anexo, después del "¡Gracias!": arquitectura, versiones del MVP, anuncio de la demo, Scrum + PRINCE2 y plan de pruebas (sus cifras quedan en la lámina de sistema de calidad).
- **Reparto:** Lisandra 1, 2, 11 y 13 · Abraham 3, 9 y 14 · Felipe 4 y 5 · Seba abre la demo y la 12 · Bárbara 7, 8 y 10 (si no puede, Lisandra y Abraham). Notas del orador al día con quién habla y a quién le pasa la palabra.

## 2026-11-25 (registrado el 01/12) — Wokwi: lecturas con hora atrasada (tarea 53)

Abraham (con Claude). Rama `fix/wokwi-reloj-ntp`.

- **Problema (25/11, antes de presentar):** el gráfico de la nube no avanzaba. Los intervalos del Edge se cerraban con solo 5 a 10 lecturas (deberían ser ~180) y Oficinas se reconectaba al broker antes de cada envío.
- **Causa:** con los dos Wokwi abiertos, y sobre todo con la ventana en segundo plano, la simulación corría a ~⅓ de la velocidad real. El reloj del ESP32 se ponía en hora una sola vez y se atrasaba, así que las lecturas caían en intervalos que el Edge ya había cerrado. Además, el keepalive MQTT (15 s de reloj simulado) pasaba de ~45 s reales y el broker cortaba la conexión.
- **Arreglo en los dos sketches:** `sntp_set_sync_interval(15000)` (la hora se corrige cada 15 s), pantalla OLED cada 3 s en vez de 1 s (menos carga) y `mqttClient.setKeepAlive(90)`.
- **Probado el 25/11:** con el cambio de NTP la hora quedó correcta y, con cada Wokwi en su propia ventana visible, las dos sedes enviaron seguido. Lo del keepalive quedó en el repo, pero no se alcanzó a probar en Wokwi.
- **Ojo:** el sketch que el equipo tiene abierto en Wokwi es una versión algo distinta a la del repo (por ejemplo, el Edge recibía `energia_kw` = solo climatización en Oficinas). Conviene alinearlos antes del examen.

## 2026-12-01 — Se quita el nombre "Nota 3" (tarea 52)

Abraham (con Claude). Rama `docs/tarea-52-quitar-nota-3`, [PR #93](https://github.com/Aburahamu20/Induplac/pull/93). La entrega se presentó el 25/11; se hace lo mismo que con la Nota 2 (PR #29).

- **Renombrados:** `docs/nota-3.md` → [`docs/pauta-mvp.md`](pauta-mvp.md) y `docs/nota-3/` → [`docs/mvp/`](mvp/) (contenido igual).
- **Títulos y textos** sin "Nota 3" en README, AGENTS/CLAUDE/GEMINI, CONTEXTO, guía, tablero, Ansible y los documentos de `mvp/`. Donde decía "preparando la Nota 3" ahora dice que se entregó el 25/11 y que lo siguiente es el examen (16/12).
- **Tablero:** la tarea 17 (PPT) pasa a ✅ (presentada el 25/11).
- **Bitácora:** no se reescribe (es historial); solo se arreglaron sus links a las rutas nuevas.
- **No se tocó:** `ansible/inventario.ini` (cada uno lo tiene con sus IPs y marcado con `skip-worktree`; cambiarlo haría fallar el `git pull`), el Canva (título "Induplac IoT Nota 3" y la portada) ni la rama `fix/wokwi-reloj-ntp` (arreglo del reloj de Wokwi, todavía sin PR).

## 2026-12-01 — Docs al día: CONTEXTO, ciberseguridad y RACI/Gantt (tarea 54)

Abraham (con Claude). Rama `docs/tarea-54-docs-al-dia`, [PR #95](https://github.com/Aburahamu20/Induplac/pull/95).

- **Por qué:** al cargar el repo en el cuaderno "Induplac IoT" de Gemini, Gemini detectó que 3 documentos contradecían a los demás. Se revisó contra el repo y tenía razón.
- **[`CONTEXTO.md`](CONTEXTO.md):** "Última actualización" al 01/12. §3 y §4.1: el Edge corre en 2 EC2 del lab en la demo (decisión del 18/11) y la Raspberry Pi sigue siendo el diseño. §4.3 y §4.7: VPN y API privada como *solo diseño*; en la demo, HTTPS con clave de ingesta. §4.8: los 3 grupos del 21/10 quedan marcados como reemplazados por los 4 del 02/11. §6 y §7: estado al 01/12 (MVP presentado el 25/11, tareas 20 y 31 listas, 23/29/44 en curso, examen del 16/12).
- **[`ciberseguridad.md`](ciberseguridad.md):** estaba al 08/10. VPN y API privada como diseño (y lo que se usa en la demo), tabla RBAC con los 4 grupos (la misma del README §10), MFA obligatorio para jefes y admins vía dashboard, auditoría que no se borra y pruebas de verificación con los roles nuevos.
- **[`roles-raci-gantt.md`](roles-raci-gantt.md)** (de Bárbara): no se rehicieron las tablas. Se agregó una nota arriba con lo que cambió después del 21/10 y el hito 5.3 pasó a *Cumplido*. El Excel no se tocó: **que Bárbara revise** si quiere actualizar tablas y Excel.
- **Tablero:** la tarea 53 (reloj de Wokwi) pasa a ✅ (PR #94 mergeado).
- **Segunda revisión de Gemini (PR #96, parte 2):** el PR #95 se mergeó antes de que llegara este commit, así que va en un PR aparte. Gemini encontró lo mismo en otros 2 documentos de diseño. [`arquitectura.md`](arquitectura.md): nota arriba (diseño vs. demo), roles nuevos en el comentario de la tabla `roles` y §3.5 VPN como *solo diseño*. [`decisiones-tecnicas.md`](decisiones-tecnicas.md): ADR-02 *aceptado como diseño* y ADR de MFA con los 4 grupos. [`pauta-mvp.md`](pauta-mvp.md): marcada como presentada el 25/11. `mvp/prince2.md` y `mvp/backlog.md` no se tocaron: son la foto al 24/11 de lo que se presentó.
- **Pendiente:** después del merge, reemplazar en el cuaderno de Gemini los archivos que cambiaron (📋 Reimporta). Las tablas de `roles-raci-gantt.md` quedan a decisión de Bárbara.

## 2026-12-04 — Evidencias: no se grabó el ensayo ni la presentación (tarea 55)

Abraham (con Claude). Rama `docs/tarea-55-evidencias-cierre`, [PR #97](https://github.com/Aburahamu20/Induplac/pull/97).

- **Por qué:** en la tercera revisión del cuaderno, Gemini marcó que [`mvp/evidencias.md`](mvp/evidencias.md) seguía con las grabaciones en ⏳.
- **Hecho:** las dos filas de *Grabación* (ensayo del 24/11 y presentación del 25/11) quedan en ❌ *No se grabó*, confirmado por Abraham.
- **Pendiente, por decidir:** crear la versión `v1.0` en GitHub (en [`devops.md`](devops.md) se planeaba para el 25/11 y no se creó; hoy existen `v0.1` a `v0.7`). Las capturas `demo-2` a `demo-8` de evidencias siguen en ⏳.

## 2026-12-04 — "Prototipo" en vez de "demo" al hablar del sistema (tarea 56)

Abraham (con Claude). Rama `docs/tarea-56-prototipo`, [PR #98](https://github.com/Aburahamu20/Induplac/pull/98).

- **Decisión (Abraham):** el dashboard y el sistema en el Learner Lab son reales, no una maqueta. Cuando se habla del sistema que corre en AWS se dice **prototipo**; **demo** queda solo para el acto de mostrarlo en vivo (la demo del 21/10, el `guion-demo.md`, el panel de simulación de fallas).
- **Cambiado:** las frases agregadas en la tarea 54 y otras del mismo tipo en [`CONTEXTO.md`](CONTEXTO.md), [`ciberseguridad.md`](ciberseguridad.md), [`arquitectura.md`](arquitectura.md), [`decisiones-tecnicas.md`](decisiones-tecnicas.md) y la nota de [`roles-raci-gantt.md`](roles-raci-gantt.md). En [`mvp/evidencias.md`](mvp/evidencias.md) la sección pasa a llamarse *Capturas del dashboard* (los archivos `demo-*.png` mantienen su nombre).
- **De paso:** en `CONTEXTO.md` §3, la API local del Edge figuraba como pendiente; está lista desde el 29/10 (tarea 22).
- **No se tocó:** las menciones históricas (demo del 21/10, "demo 100 % en Wokwi" del 14/10) ni el resto de los documentos.
- **Tablero:** la tarea 55 pasa a ✅ (PR #97 mergeado).

## 2026-12-04 — Gemini lee el repo desde un Proyecto de Drive + v1.0 (tarea 57)

Abraham (con Claude). Rama `docs/tarea-57-gemini-regla`, [PR #99](https://github.com/Aburahamu20/Induplac/pull/99).

- **Flujo nuevo:** 16 documentos del repo se copian a `Mi unidad/Induplac-Gemini` con `actualizar-gemini.bat` (hace `git pull` y copia con nombres `01-README.md` … `16-roles-raci-gantt.md`). Esa carpeta es la fuente del **Proyecto de Drive "Induplac IoT"**, así que Gemini lee siempre la última versión sin borrar ni volver a subir archivos. El script vive solo en el PC de Abraham, no en el repo.
- **[`GEMINI.md`](../GEMINI.md):** nueva sección con la regla de vigencia (manda `CONTEXTO.md` + la última entrada de la bitácora; los documentos con fecha son fotos; prototipo vs. diseño). Antes había que pegársela a Gemini a mano.
- **`v1.0` creada** (04/12, por Abraham) sobre `a648528`, el último merge antes de presentar (PR #92). Al día en [`devops.md`](devops.md) y en la [guía](GUIA-EQUIPO.md).
- **Tablero:** la tarea 56 pasa a ✅ (PR #98 mergeado).


## 2026-12-05 — App para celular (PWA), fase 1 (tarea 58)

Abraham (con Claude). Rama `feature/tarea-58-pwa`, [PR #100](https://github.com/Aburahamu20/Induplac/pull/100).

- **Decisión (Abraham, para el examen del 16/12):** la app para celular se hace como **PWA**, en 3 fases: se instala (58), vistas para pantalla chica (59) y avisos de alertas en el celular con Web Push (60, con Felipe). La app usa la **versión en la nube** (S3, HTTPS): los avisos necesitan internet y la app está pensada para jefes y admins fuera de la planta. El dashboard de planta sigue en el Edge, sin cambios.
- **Hecho:** `vite-plugin-pwa` 2.0.0 (compatible con Vite 8) en `dashboard/vite.config.ts`: manifiesto (`manifest.json`, para que S3 lo sirva bien), *service worker* que se actualiza solo e íconos en `dashboard/public/` (también arregla el `favicon.svg`, que el `index.html` pedía y no existía). Metadatos para iPhone en `index.html`.
- **Qué guarda el celular:** solo los archivos de la app. Los datos (API Gateway) y el login (Cognito) no se guardan; siempre se piden en vivo.
- **`start_url` = `index.html`:** el bucket S3 no sirve `index.html` en la raíz.
- **Build de planta:** `npm run build:planta` no incluye la PWA (se desactiva en ese modo).
- **Probado (Chrome sin pantalla, vista de celular):** el *service worker* queda activo, el manifiesto no tiene errores, Chrome no reporta problemas para instalarla y la app abre sin conexión. `npm run lint` y el control de dependencias (`audit-ci`) pasan.
- **Ícono (Gemini, elegido por Abraham):** la opción 3, con la planta (naranjo) y las oficinas (azul) unidas por una línea de pulso, en los colores de cada sede en el dashboard. Gemini avisó que esta opción ocupa ~73 % del ancho, más que el 60 % pedido. Medido aquí: cabe justo en el círculo que Android respeta, así que la versión *maskable* (`icono-maskable-512.png`) lleva un 15 % más de margen. Reemplaza al ícono provisorio y al `favicon.svg` (ahora `favicon.png`).
- **Investigación de Gemini (PWA vs. nativa, pasos de instalación):** revisada. Los pasos de iPhone (*Abrir como app web*) se confirmaron en la ayuda oficial de Apple para iOS 26. Con eso se completaron la guía (§11 y la pregunta "¿por qué PWA y no app nativa?") y el README.
- **Para la fase 3 (tarea 60):** en iPhone cada aviso debe mostrar una notificación visible (iOS no acepta avisos silenciosos).
- **Pendiente:** probar la instalación en un Android y un iPhone reales después de publicar en S3.

## 2026-12-11 — App para celular, fase 2: pantallas para el celular (tarea 59)

Abraham (con Claude). Rama `feature/tarea-59-app-movil`, [PR #101](https://github.com/Aburahamu20/Induplac/pull/101) (va sobre el PR #100 de la fase 1).

- **Barra de pestañas abajo** (solo bajo `lg`): la pantalla de inicio del rol, *Alertas* con el número de activas, *Histórico* (o *Estado* si el rol no ve histórico) y *Más*, que abre el menú lateral de siempre. Sale de las mismas reglas de permisos del menú (`pestanasMovil` en `pantallas.tsx`). En el celular se quitaron el botón ☰ y la campana de la cabecera, porque la barra ya los reemplaza.
- **Resumen rápido por sede** (`components/Movil.tsx`) arriba de la pantalla de inicio: alertas activas (y críticas) y estado del enlace de cada sede que ve el usuario. Se pinta verde, amarillo o rojo, y un toque lleva a la sede si el rol la puede ver.
- **Cabecera compacta** con nombre corto (*Resumen*, *Planta*…) y sin la fecha en el celular. **Tarjetas KPI en 2 columnas**: el Resumen pasó de ~2.350 px a ~1.790 px de alto en un iPhone de 390 px.
- **Arreglos de paso:** en *Umbrales*, los botones Descartar/Guardar se salían de la pantalla en el celular. El botón *Demo* sube para no tapar la barra. El logo "IP" del menú y del login pasa a ser el ícono de la app (`public/logo.png`).
- **Probado** con capturas de 390 px como jefe, operario y admin (todas las pantallas sin desborde horizontal, alertas inyectadas y sede sin internet) y a 1.280 px: en el computador queda igual. `tsc`, `lint` y los dos builds pasan.
- **Revisión de diseño con Gemini** (capturas antes/ahora). Se aplicó:
  - **Dato viejo** (`components/datoViejo.ts` y `DeSede.tsx`): si una sede no está enviando datos a la nube, sus tarjetas se ven atenuadas, sin barra, y con "Último dato hh:mm". Antes mostraban el último valor como si fuera en vivo. En el dashboard de planta (origen `edge`) no se atenúa, porque ahí los datos siguen en vivo.
  - **Tarjeta en nivel crítico con borde rojo**, como los cuadros de sede.
  - La etiqueta SIMULADOS ya no se corta ("SI…"): ahora se acorta el subtítulo.
  - El botón *Demo* se esconde con el menú abierto.
- **No se aplicó, con su razón:**
  - El rojo de texto (`#ef4f4f`) ya tiene 4,7:1 de contraste sobre el panel y cumple WCAG AA (≥ 4,5:1). Cambiarlo afectaba todo el dashboard.
  - Los puntos de color ya siguen la misma regla: rojo si hay alertas críticas, amarillo si no hay datos o hay alertas.
  - El botón *Demo* solo existe en el modo de demostración, no en el dashboard publicado.
  - No se acortaron los títulos de las tarjetas, porque son los mismos del computador.
- **Pendiente:** avisos de alertas en el celular (tarea 60, con Felipe).

## 2026-12-11 — Link para instalar la app, iPhone y arreglos del celular (tarea 62)

Abraham (con Claude). Rama `feature/tarea-62-instalar`, [PR #102](https://github.com/Aburahamu20/Induplac/pull/102).

- **Prueba en celular real (Samsung, 11/12):** la app quedó instalada desde Chrome y funciona con los datos del Learner Lab. En Samsung Internet la opción está en el ícono ⬇ de la barra de direcciones.
- **Pedido de Abraham:** un link para instalar sin pasos de navegador, que se adapte bien a iPhone, y avisos al celular de alertas y de sede sin conexión. Los avisos quedan para el 12/12 con Felipe (tareas 60 y 61).
- **Página `#instalar`** (`components/Instalar.tsx`, `instalar.ts`): no pide sesión. En Android muestra un botón que abre el aviso de instalación del navegador. El evento `beforeinstallprompt` se guarda apenas carga la página, porque puede llegar antes de abrir la pantalla. Chrome solo lo entrega después de que la persona toca la página y pasan ~30 s, así que mientras tanto se muestran los pasos a mano. En iPhone no existe ese evento (Apple no lo permite), así que se muestran 4 pasos. Si el link se abre dentro de Instagram o Facebook, avisa que hay que abrirlo en Chrome. En el computador muestra un QR. En el build de planta no existe.
- **QR para la presentación:** `docs/app/qr-instalar.png`, apunta a `https://induplac-dashboard-aslfb.s3.us-east-1.amazonaws.com/index.html#instalar`. Si el bucket cambia (por ejemplo, otro Learner Lab), hay que generarlo de nuevo.
- **iPhone:** `viewport-fit=cover` y márgenes `env(safe-area-inset-*)` en la cabecera, el menú, la barra de abajo y el botón Demo. **Falta probarlo en un iPhone real**, porque no se puede simular bien.
- **Arreglos vistos en el Samsung:** el cuadro de estado del pie del menú se oculta en el celular, porque tapaba "Estado de las sedes". El resumen rápido dice "Sin alertas activas · N reconocidas": antes decía "Sin alertas" aunque hubiera una alerta reconocida con el valor todavía alto. El botón "Salir" es más grande para tocarlo.
- **Probado** con capturas de Android, iPhone, navegador dentro de Instagram y computador. El botón de instalar se probó con un evento simulado: abre el aviso y después muestra "App instalada". `tsc`, `lint` y los dos builds pasan.

## 2026-12-11 — La app instalada se actualiza sola (tarea 63)

Abraham (con Claude). Rama `feature/tarea-63-actualizar`, [PR #103](https://github.com/Aburahamu20/Induplac/pull/103).

- **Problema (visto en el Samsung):** después del deploy, la app instalada mostraba la versión anterior la primera vez que se abría: el link `#instalar` llevaba al panel. Se veía bien recién al cerrarla y abrirla de nuevo.
- **Arreglo:** `main.tsx` registra el *service worker* con `registerSW` (`vite-plugin-pwa`, `injectRegister: false`). Busca una versión nueva al abrir la app, al volver a ella (`visibilitychange`) y cada 1 hora. Con `autoUpdate`, cuando la versión nueva se activa, la página se recarga sola.
- **Probado** con Playwright: con la app abierta se publicó un build nuevo, y al volver a la pestaña se recargó sola con el bundle nuevo. El build de planta sigue sin *service worker*.

## 2026-12-11 — Gráficos alineados por hora (tarea 64)

Abraham (con Claude). Rama `feature/tarea-64-graficos`, [PR #104](https://github.com/Aburahamu20/Induplac/pull/104).

- **Visto en el Samsung con datos reales:** en el Resumen, el gráfico de consumo eléctrico mostraba un solo punto (19:30), aunque Planta tenía datos desde las 19:00. Además, la línea azul de Oficinas no tenía área debajo como la naranja.
- **Causa:** el gráfico tomaba las horas de la primera serie (Oficinas) y emparejaba los valores por posición. Si una sede tenía menos intervalos, se cortaba el eje o los valores quedaban en la hora equivocada. Al gráfico de agua le pasaba lo mismo. El área estaba puesta solo para Planta.
- **Arreglo** (`graficos.tsx`): una función `alinear` junta las horas de todas las sedes y pone cada valor en su hora; donde falta un dato queda un hueco. Las dos sedes llevan área. Si una sede tiene un solo dato, se dibuja el punto.
- **Ojo para el examen:** en el Learner Lab hay pocos datos (Wokwi partió ~19:00), por eso el gráfico de 8 horas se ve corto y las tarjetas dicen "Sin promedio histórico aún". Se arregla cargando historia con `backend/scripts/simular_edge.py`, quedó para el 12/12 con Felipe.

## 2026-12-12 — Edge y nube se respaldan mutuamente (tarea 66)

Abraham (con Claude). Rama `feature/tarea-66-edge-recuperar`, [PR #107](https://github.com/Aburahamu20/Induplac/pull/107). La prueba en el lab la hace Felipe.

- **Pedido de Abraham:** que todo sea automático, para la defensa de "¿qué pasa si se borra AWS?" y "¿si se rompe el Edge?".
- **Edge nuevo → se restaura solo:** al arrancar con la base vacía y con enlace, baja de la nube (`GET /edge/historia`, clave de ingesta, de a 7 días) las últimas 4 semanas + 1 día de intervalos y alertas, ya marcados como sincronizados. Con eso vuelve la regla de energía (promedio de 4 semanas) y el dashboard de planta. Las horas hombre continúan desde el último valor de la nube. Si no hay internet, reintenta sin frenar al Edge. Solo hay que cambiar el equipo: el repuesto se deja preparado con Ansible.
- **Nube restaurada → el Edge le devuelve su historia:** `python recuperar.py reenviar --desde AAAA-MM-DD`. El Edge nunca borra sus intervalos. Se sube como carga histórica (`historico: true`), así la nube no recalcula alertas viejas. Es idempotente.
- **Probado:** 8 pruebas nuevas del Edge (68 en total) y la ruta de la API contra AWS simulado (moto): 200 intervalos, alerta, 401 sin clave y 400 con más de 8 días.
- **Para el examen:** el buffer del ESP32 es de ~1.500 lecturas (≈2 h) en el diseño y de 50 (≈4 min) en Wokwi. Eso es lo único que se pierde si el Edge está caído más tiempo.
## 2026-12-12 — Respaldo diario de la nube a us-west-2 (tarea 65)

Abraham (con Claude). Rama `feature/tarea-65-respaldo`, [PR #106](https://github.com/Aburahamu20/Induplac/pull/106). La puesta en marcha en AWS y el simulacro los hace Felipe.

- **Para la defensa de "¿qué pasa si se borra AWS?":** Felipe propuso tener la nube duplicada en otra región. Abraham la consideró muy cara. Se eligió la estrategia **"respaldo y restauración"** de AWS (la más barata de las 4): se copian los **datos** a otra región, no los servidores. El Learner Lab permite **us-east-1 y us-west-2**, así que el respaldo queda en us-west-2.
- **Lambda `induplac-respaldo`** (Python, solo boto3, EventBridge diario): copia cada tabla DynamoDB (datos con sus tipos + esquema para recrearla) y los usuarios de Cognito (sin contraseñas, que Cognito no entrega) a S3 en us-west-2 (`respaldos/AAAA-MM-DD/` + `manifiesto.json`). Activa PITR en las tablas que no lo tengan; hasta ahora solo alertas y auditoría lo tenían.
- **`scripts/restaurar_respaldo.py`:** crea las tablas que falten, carga los datos y, con `--pool`, recrea los usuarios con grupo, sede y clave temporal. Muestra cuánto tardó. `--sufijo simulacro` restaura con otro nombre para el simulacro sin tocar nada real.
- **Probado** con 8 pruebas y de punta a punta contra AWS simulado (moto): respaldo y restauración en us-west-2 sin perder tipos, con el usuario y su grupo.
- **Corrección para la defensa:** el buffer del ESP32 del **diseño** es de ~1.500 lecturas (≈2 h, `modo-offline.md`). El de **Wokwi** es de 50 (≈4 min), por la memoria del simulador.
## 2026-12-12 — Avisos al celular: alertas y sedes sin conexión (tareas 60 y 61)

Abraham y Felipe (con Claude). Rama `feature/tarea-60-61-avisos`, [PR #105](https://github.com/Aburahamu20/Induplac/pull/105).

- **Pedido de Abraham:** que las alertas lleguen como notificación al celular, y que avise si una sede se queda sin conexión.
- **Diseño:**
  - La Lambda `induplac-api` (Python) guarda las suscripciones (`POST /api/avisos`, tabla `induplac-avisos`, con las sedes del token) y, cuando guarda una alerta **nueva** (`ReturnValues=UPDATED_OLD`), invoca sin esperar a la Lambda nueva `induplac-avisos`.
  - `induplac-avisos` es Node.js 22, porque la librería `web-push` es JavaScript puro. En Python habría que compilar `cryptography` para Lambda.
  - EventBridge cada 5 min: misma regla que `/api/estado` (30 min sin datos), con el estado guardado para avisar **una vez** al caer y otra al volver.
- **Decisiones:**
  - Sin DynamoDB Streams, porque la Lambda ya sabe cuándo crea una alerta.
  - Cancelar es `POST /api/avisos/cancelar` y no `DELETE`, porque el CORS de la API Gateway solo permite GET/POST.
  - La llave privada VAPID vive solo en la Lambda. La pública va en la variable del repo `VITE_VAPID_PUBLICA`.
- **Seguridad:** cada uno recibe solo sus sedes. Las suscripciones vencidas (404/410) se borran solas. El deploy se salta la Lambda si no existe en el lab. CI con pruebas y `npm audit` de la Lambda nueva.
- **Probado:** 6 pruebas Python y 6 Node. En Chromium: permiso, conversión de la llave (65 bytes), envío de la suscripción a la API, y un aviso entregado al *service worker* que se muestra y abre `#alertas`. La suscripción real con el servicio de Google/Apple solo se puede probar en un celular, después del deploy.
- **Puesta en marcha:** `backend/README.md` §8 (tabla, Lambda, variables, regla de EventBridge, deploy y evento de prueba).
- **Ajuste (12/12):** solo se avisa al celular de alertas de las **últimas 2 horas**. Si un Edge vuelve de un corte largo o reenvía su historia a una nube restaurada (tarea 66), no llega una lluvia de avisos viejos.

## 2026-12-12 — Mantener la sesión iniciada en el celular (tarea 67)

Abraham (con Claude). Rama `feature/tarea-67-sesion`, [PR #108](https://github.com/Aburahamu20/Induplac/pull/108). Felipe revisa el app client de Cognito (`backend/README.md` §10).

- **Pedido de Abraham:** iniciar sesión cada vez que entra a la app aburre. **Causa:** el dashboard solo guardaba el IdToken de Cognito (1 hora) y no lo renovaba.
- **Decisión (Abraham):** casilla "Mantener la sesión iniciada en este dispositivo", con **30 días** para operarios y jefes y **7 para admins**. El tope de los admins lo pone el dashboard, porque Cognito tiene una sola duración por app client.
- **Cómo funciona:** se guarda el *refresh token* solo si se marcó la casilla. La app restaura la sesión al abrir con el token vencido y lo renueva sola 5 min antes de que venza (también al volver de segundo plano). Si el token fue revocado, la cuenta desactivada o le quitaron el grupo, se borra lo guardado y pide entrar de nuevo.
- **Salir:** ahora usa `RevokeToken` (cierra solo ese dispositivo). Antes `GlobalSignOut` cerraba la sesión en todos los dispositivos del usuario.
- **Probado** con Playwright contra un Cognito simulado (operario y admin-general): tope de 30 y 7 días, renovación automática, reapertura sin clave y Salir con `RevokeToken`.

## 2026-12-12 — Se perdió el Learner Lab: la nube con un comando (tarea 68)

Abraham (con Claude). Rama `feature/tarea-68-cloudformation`, [PR #109](https://github.com/Aburahamu20/Induplac/pull/109).

- **Qué pasó:** a las 22:44 el Learner Lab de Felipe **se desactivó** ("AWS account deactivated"). El contador marcaba US$33,2 de 50, pero se actualiza cada 8 a 12 horas: lo más probable es que se agotara el presupuesto. Se perdió todo lo de esa cuenta, **incluido el respaldo en us-west-2** (misma cuenta). El código, las guías y el broker EMQX están a salvo. Se le escribió al profe para ver si se recupera; no se presionó *Reset*.
- **Qué se hizo:** carpeta `infra/` con CloudFormation para recrear **toda la nube con un comando** desde AWS CloudShell (`bash infra/desplegar.sh`):
  - `plantilla.yaml` (us-east-1): 5 tablas con PITR, Lambdas `induplac-api`, `induplac-avisos` y `induplac-respaldo`, API HTTP con `cognito-jwt` en `/api/*`, Cognito (sin auto-registro, MFA TOTP opcional, `custom:sede`, 4 grupos, refresh de 30 días con revocación), bucket del dashboard y reglas de EventBridge. Opcionales: RDS + `induplac-config` (`CON_RDS=si`) y las 2 EC2 del Edge (`CON_EDGES=si`).
  - `respaldo-us-west-2.yaml`: el bucket del respaldo, con expiración a 30 días.
  - `desplegar.sh`: genera los secretos (o reusa los de antes) en `~/induplac-secretos.env` sin mostrarlos, empaqueta las Lambdas, crea las pilas, carga el esquema de RDS, hace el primer respaldo, mide el tiempo e imprime las 4 variables del repo.
  - `crear_usuario.sh`: el primer admin; Cognito manda la clave temporal al correo.
- **Decisiones:**
  - Todo usa `LabRole`, porque el lab no deja crear roles. CloudFormation sí está permitido.
  - La protección contra borrado de `induplac-auditoria` la pone el script **después** de crear la pila: en la plantilla, una creación fallida quedaría en `ROLLBACK_FAILED`.
  - El esquema de RDS pasó a `backend/lambda_config/esquema.py`, compartido por `crear_tablas_rds.py` y por la Lambda. La Lambda lo crea con el evento directo `{"accion": "inicializar_bd"}`, que no llega desde la API. Así ya no hay que abrir RDS a `0.0.0.0/0` como el 20/10.
  - El grupo viejo `administrador` no se recrea (se usa `admin-general`).
- **Deploy:** se salta `induplac-config` si no existe (nube sin RDS), falla con un mensaje claro si falta una variable del repo, y avisa si `VITE_VAPID_PUBLICA` está vacía (lo que pasó con los avisos hoy).
- **Probado:** `cfn-lint` sin errores (también en CI), 7 pruebas de `induplac-config` (2 nuevas: crear el esquema y que no se dispare desde la API), el script de punta a punta con la AWS CLI simulada, y la pila en AWS simulado (moto) para tablas, Lambdas, bucket y reglas. **Falta la prueba real**, en el lab nuevo.
- **Lección para la defensa** (en `docs/continuidad.md`): el respaldo en otra **región** no sirve si se pierde la **cuenta**. En producción, otra cuenta de AWS con S3 Object Lock, infraestructura como código y alerta de presupuesto.

### Siguen abiertos
- [ ] Respuesta del profe sobre el lab de Felipe.
- [ ] Correr `infra/desplegar.sh` en el lab nuevo, actualizar las variables del repo y anotar el tiempo total en `docs/continuidad.md`.
- [ ] Regenerar `docs/app/qr-instalar.png` y el link de instalar del README con el bucket nuevo.
- [ ] Actualizar `aws_api_url` en `ansible/group_vars/edge.yml` con la API nueva.

## 2026-12-15 — La nube recuperada en otra cuenta y la recuperación probada (tarea 69)

Abraham y Felipe (con Claude). Rama `feature/tarea-69-recuperacion-real`.

- **Profe:** no administra ese laboratorio y no puede reactivarlo. Se le pidió más plazo, sin respuesta todavía.
- **Nube nueva (14/12, 23:35 a 00:09):** en la cuenta de Abraham con `infra/desplegar.sh`. La primera vez falló: Cognito ya no acepta `UnusedAccountValidityDays` (`cfn-lint` no lo detectaba). Sin esa línea, 1 min 53 s. Historia de 29 días cargada con el simulador, porque la original se perdió.
- **Edges (15/12):** instalados desde CloudShell con `infra/instalar_edges.sh`. Cada uno recuperó solo 2.736 intervalos. Las 2 EC2 tienen Elastic IP: **liberarlas después del examen**, porque cobran aunque estén apagadas.
- **RDS:** agregado en 10 min 14 s. Umbrales y Auditoría probados.
- **Avisos:** AWS los envía en el momento. Una alerta tardó unos 3 minutos en llegar al teléfono.
- **Recuperación:** simulacro, respaldo diario de los Edge, nube completa en us-west-2 (2 min 38 s), Edges cambiados de región y de vuelta, y kit. Tiempos en [`continuidad.md`](continuidad.md).
- **Correcciones:**
  - `continuidad.md` decía que los Edge habían salvado los datos. En el prototipo no fue así: estaban en la misma cuenta.
  - Volver a correr `desplegar.sh` sin `CON_EDGES=si` borraba los 2 Edge. Ahora se conservan, y el script se detiene si una imagen nueva de Ubuntu los fuera a reemplazar.
  - RDS no usa la zona `use1-az3`, donde Lambda no admite subredes.
- **Sin probar en AWS real:** la versión del repo de `simulacro.sh` (sus pasos 3 y 4 se corrieron a mano) y las 2 protecciones nuevas de `desplegar.sh`.

### Siguen abiertos
- [ ] Presentación, documentación técnica, demo grabada y ensayo.
- [ ] Después del examen: apagar RDS, liberar las Elastic IP y borrar lo de us-west-2 si no se usa.

## 2026-12-15 (noche) — Recuperación sin depender de GitHub (tarea 70)

Abraham (con Claude). [PR #112](https://github.com/Aburahamu20/Induplac/pull/112).

- **Kit completo:** suma las librerías de Python, el dashboard de la nube y el de planta ya compilados, y `RECUPERAR.sh`, que reconstruye todo con un comando. Pesa unos 50 MB. Hay que **volver a generarlo**: el del 15/12 en la tarde no trae esto.
- **Dashboard sin recompilar:** se compila con marcas y al recuperar se cambian por los valores de la nube nueva (`configurar_dashboard.py`).
- **Edge desde el kit:** Ansible acepta `codigo_local`, `librerias_local` y `dashboard_local`. Vacíos, instala como siempre.
- **Otra región con us-east-1 caída:** `otra_region.sh` ya no depende de la principal.
- **Probado aquí:** armar el kit de verdad; recuperar solo desde el zip contra un AWS simulado (moto) con GitHub, npm y PyPI bloqueados; las tareas de Ansible del kit en un equipo local, dos veces (la segunda no cambió nada); y la otra región con la principal caída.
- **Falta en AWS real:** todo lo anterior. `RECUPERAR.sh` necesita una cuenta sin la nube de Induplac.

## 2026-12-16 — Tablero al día y CI de `main`

Abraham (con Claude). Rama `docs/tablero-al-dia`.

- **Cerradas, porque ya estaban hechas:** tarea 12 (pipeline, PR #21, en `main` desde el 21/10) y tarea 23 (Wokwi de las dos sedes, PR #78, probado el 18/11, el 25/11 y el 15/12).
- **Siguen abiertas:**
  - 18: no hay registro de un ensayo completo.
  - 29: falta la prueba con el Edge corriendo (reconocer una alerta sin conexión, reconectar y verla en la auditoría de la nube).
  - 43: faltan capturas del dashboard y de Wokwi.
  - 44: el Edge todavía usa umbrales fijos; no se ha empezado.
  - 70: el código está en `main`; falta probarlo en AWS real.
- **CI de `main` en rojo tras el PR #112:** falló `test_login_completo_con_registro_de_mfa_y_codigo`. No es un error del login: la prueba reutiliza un código MFA y espera un 401, pero el período de 30 segundos cambió justo entre los dos pasos y el código enviado era nuevo. Se reprodujo controlando el reloj. Al repetir el control, quedó 6 de 6 en verde.
- **Pendiente (después del examen):** fijar el reloj en esa prueba para que no vuelva a fallar.

## 2026-12-16 (tarde) — Cierre de las tareas 18 y 29

Abraham (con Claude). Rama `docs/cierre-tareas-18-29`.

- **Decidido (Abraham):** se cierran la 18 (guion y ensayo) y la 29 (auditoría local del Edge), porque lo que faltaba no es prioritario.
- **Queda dicho:** no hay registro de un ensayo completo ni de la prueba de punta a punta de la 29. Su código está en `main` y tiene pruebas automáticas.
- **Siguen abiertas:** 43, 44 y 70.

## 2026-12-16 (tarde) — Vite 8.3.8 por una vulnerabilidad nueva

Abraham (con Claude). En el mismo [PR #114](https://github.com/Aburahamu20/Induplac/pull/114).

- **Qué pasó:** el control de dependencias bloqueó el PR por `GHSA-p4f5-76q4-ffq7` (crítica): permite ejecutar código si el **servidor de desarrollo** de Vite queda expuesto a la red.
- **No afectó al dashboard publicado**, que son archivos ya compilados.
- **Hecho:** Vite pasó de 8.3.4 a 8.3.8, dentro de la misma 8.3. El lint y la compilación de los dos dashboards (nube y planta) pasan.
- **Para el equipo:** correr `npm install` en `dashboard/` después de actualizar. No hace falta volver a desplegar.

## 2026-12-18 — Cierre del proyecto (tarea 71)

Abraham (con Claude). Rama `docs/cierre-proyecto`, [PR #115](https://github.com/Aburahamu20/Induplac/pull/115).

- **Examen final (16/12):** presentación de 15 minutos (18 láminas en Canva), documentación técnica de 9 páginas y demo en vivo. **Nota 7,0.**
- **AWS apagado.** Para volver a levantar el prototipo: `infra/desplegar.sh` (`infra/README.md`).
- **README:** el estado pasa a "proyecto terminado" y lo que seguía abierto queda como **mejoras futuras**: umbrales en el Edge (tarea 44), evidencias (tarea 43), kit sin GitHub en AWS real (tarea 70, pausada) y el reloj de la prueba de MFA.
- Gracias al equipo: Bárbara, Felipe, Seba y Lisandra.
