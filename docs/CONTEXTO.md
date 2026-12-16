# 🧠 CONTEXTO MAESTRO DEL PROYECTO — Induplac IoT

> **Documento de transferencia de contexto para asistentes y desarrolladores:**  
> Este documento condensa la visión, la filosofía de diseño, los requisitos, las discusiones de ingeniería y el estado del proyecto **Induplac IoT**. Si eres una IA o un desarrollador que retoma este repositorio, este archivo te otorga todo el contexto conversacional previo sin necesidad de acceder al historial de chats.
>
> **Última actualización:** 2026-12-01 — MVP presentado el 25/11; Edge en 2 EC2 del lab (una por sede); VPN solo como diseño; 4 grupos de Cognito por rol y sede. Siguiente: examen del 16/12 (ver §7).
>
> **Antes:** 2026-10-21 — MVP funcionando de punta a punta para la demo: Wokwi → EMQX → Edge (SQLite) → AWS (API Gateway, Lambda, DynamoDB, RDS) → dashboard en S3, y Cognito con MFA probado. Reparto de datos: alertas en DynamoDB, cuentas en Cognito y RDS solo configuración. El detalle está en `docs/notas-de-avance.md`.

---

## 1. Visión del Proyecto

### 1.1. ¿Qué es Induplac IoT?
Es una **plataforma IoT industrial de arquitectura híbrida (Edge + Cloud)** concebida para centralizar, monitorear, comparar y anticipar el comportamiento energético y operacional de **dos sedes físicas** de la empresa:
- **Local 1 (Planta / Taller):** Enfocado en maquinaria pesada de fabricación, consumo eléctrico de fuerza, flujo de agua industrial, tableros producidos y radiación solar en zonas de carga.
- **Local 2 (Oficinas / Administración):** Enfocado en consumo eléctrico de climatización e iluminación, agua sanitaria y dotación de personal.

### 1.2. ¿Para quién es?
- **Empresa de Referencia:** **Induplac** (empresa real del sector manufacturero/construcción en Chile).
- **Entorno Académico:** Proyecto desarrollado para **Duoc UC (Sede Plaza Norte)** en la asignatura **SIY6122 — Problemáticas Globales y Prototipado**, Sección 002V.
- **Docente:** **Marco Antonio Perelli**.
- **Equipo de Desarrollo:** Abraham Castro Romero, Sebastián Fuentes Cortés, Lisandra González Hernández, Felipe Murúa Lobos, Bárbara Saavedra Fernández.
- **Proyecto Hermano / Predecesor:** *Project You Shall Not Pass* (repositorio de referencia donde el equipo ya implementó control de acceso con RFID, reconocimiento facial, AWS y Edge). Se mantiene la misma filosofía de documentación, rigor visual (badges Shields.io, Mermaid) y arquitectura de continuidad operacional.

### 1.3. ¿Qué problema resuelve?
En plantas industriales, la información de consumos suele estar dispersa en boletas mensuales o medidores analógicos que nadie revisa a tiempo. Induplac IoT resuelve:
1. **Detección tardía de anomalías:** Identificar si una máquina quedó encendida fuera de turno o si hay una fuga de agua, en vez de enterarse 30 días después con la factura.
2. **Seguridad ocupacional y ambiental:** Monitoreo del índice de radiación UV en patios exteriores para alertar y proteger a operarios bajo normativa de salud laboral.
3. **Pérdida de visibilidad ante cortes de red:** Si se corta la fibra óptica en la planta, los sistemas 100% cloud quedan inoperativos. Induplac IoT garantiza que el taller siga monitoreando y recibiendo alertas en local, **exactamente igual que con conexión**.

---

## 2. Funcionalidades Planeadas

### 2.1. Funcionalidades Implementadas / Especificadas a la Fecha
- [x] **Arquitectura híbrida completa:** Wokwi (ESP32) ➔ Broker MQTT ➔ Edge Gateway (Raspberry Pi en el diseño; en el prototipo, una EC2 por sede en el Learner Lab — ver §4.1. SQLite, agregación de 15 min, alertas locales, dashboard de planta) ➔ VPN IPsec (solo diseño; en el prototipo, HTTPS — ver §4.7) ➔ AWS (API Gateway + Lambda + DynamoDB + RDS) ➔ Dashboard de gerencia.
- [x] **Diseño de ciberseguridad en 5 capas (`docs/ciberseguridad.md`):** MQTTS con TLS (8883), validación de límites físicos, SQLite con checksum, idempotencia por intervalo, VPN IPsec, RBAC con MFA para roles con permisos de escritura y cumplimiento con la Ley 19.628 de Chile.
- [x] **Infraestructura de red y conectividad segura (`infrastructure/README.md`):** VLANs IoT (`192.168.10.0/24` y `192.168.20.0/24`), VLAN de operarios con acceso solo HTTPS al Edge, *Zero Inbound Ports*, VPN Site-to-Site IPsec IKEv2 AES-256 hacia AWS VPC, API Gateway privada para ingesta y Security Groups referenciados (`SG-Lambda` ➔ `SG-RDS`).
- [x] **Persistencia políglota documentada (`docs/decisiones-tecnicas.md`):** DynamoDB para los intervalos de 15 min y las alertas + RDS PostgreSQL para la configuración (permisos por usuario, umbrales y catálogo).
- [x] **Especificación del modo offline y retención (`docs/modo-offline.md`).**
- [x] **Decisiones Cloud del equipo** (documento entregado 2026-10-07), integradas en este archivo.
- [x] **Estructura base del repositorio:** Carpetas `dashboard/`, `edge/`, `sensors/`, `simulation/`, `backend/`, `docs/`, `infrastructure/`, `.gitignore` y `CONTRIBUTING.md`.

### 2.2. MVP de Código (funcionando al 2026-10-21)
- [x] **Dashboard Web (React + TypeScript + Tailwind):**
  - Monitor por sede (Local 1, Local 2) y vista consolidada para gerencia.
  - Consumo actual de electricidad y agua comparado contra el promedio histórico.
  - Producción (tableros del mes y acumulado anual), HH sin incidentes e índice UV del día.
  - Alertas activas destacadas en rojo.
  - Histórico: comparación entre sedes y entre períodos.
  - Indicador de estado de enlace (`🟢 ONLINE`, `🔴 OFFLINE`, `🟡 SINCRONIZANDO`).
  - **Mismo build en dos lugares:** servido por la Raspberry Pi en planta (lee la API local) y en la nube para gerencia (lee la API pública con Cognito).
  - **Contrato de datos:** endpoints y formato JSON en `docs/api-dashboard.md`; el Edge y el backend AWS deben respetarlo.
  - **Login obligatorio para ver**, con o sin internet.
  - **Panel de Control de Demostración (Simulador de Fallas):** Botón para simular corte de red y botones para inyectar alertas de sobreconsumo o UV alto en vivo frente al docente.
- [x] **Agente Edge Gateway (Python):**
  - Escucha el broker MQTT local, valida rangos y guarda las lecturas crudas en SQLite.
  - Calcula **promedios cada 15 minutos** y los encola con `is_synced = 0`.
  - **Motor de alertas local** con las mismas reglas que la Lambda.
  - API local + servidor del dashboard de planta *(listo desde el 29/10, tarea 22)*.
  - Hilo de sincronización en lotes hacia AWS (en el prototipo por HTTPS; en el diseño, por la VPN).
- [x] **Simulador ESP32 en Wokwi (C++):** (`simulation/wokwi-local1/`)
  - Conexión a red virtual `Wokwi-GUEST`, hora por NTP. **La demo es 100 % en Wokwi.**
  - Publicación periódica de telemetría JSON vía MQTT (TLS 8883), ring buffer de 50 lecturas, OLED y botones de producción y HH.
- [x] **Backend AWS:** Lambda de ingesta y alertas (`induplac-api`), API de consulta para el dashboard, DynamoDB, dashboard en S3, RDS con la configuración y Lambda `induplac-config` (`GET /config/...`).
- [x] **Cognito con MFA:** probado en el Learner Lab (clave temporal y MFA TOTP). *Pendiente: conectarlo al dashboard, que hoy usa su login propio con clave temporal y MFA TOTP.*

### 2.3. Funcionalidades Futuras (Post-MVP)
- [ ] Despliegue en microcontroladores físicos reales con sensores SCT-013 (corriente) y caudalímetros.
- [ ] Notificaciones externas automáticas (correo, Telegram, Slack) mediante Amazon SNS o webhooks de n8n.
- [ ] Analítica predictiva de consumo con modelos sencillos de Machine Learning.
- [ ] **Usuarios de planta desde RDS:** hoy hay dos listas (Cognito en la nube y el login local del Edge, creado a mano con `edge/usuarios.py`). Idea: que el Edge descargue usuarios y permisos desde RDS cada vez que tenga internet y los use offline, para administrarlos en un solo lugar y que una baja llegue también a la planta. La clave de planta seguiría aparte (Cognito no entrega claves) y se crearía en el primer login local.
- [ ] **Auditoría y alertas que nadie pueda borrar** *(en curso, tarea 27: tabla `induplac-auditoria` con PITR y protección contra borrado, cadena de hashes y `GET /api/auditoria` desde el 02/11; `induplac-alertas` también con PITR)* (idea 2026-10-29, para la tarea de auditoría con Felipe): los registros de auditoría y de alertas no se borran ni se editan; solo se agregan (reconocer una alerta agrega un registro, no cambia el anterior). Capas: (1) el dashboard y la Lambda no tienen ninguna función de borrar o editar esos registros, ni para el admin general; (2) en DynamoDB, protección contra borrado de la tabla y recuperación a un punto en el tiempo (PITR, 35 días); (3) cada registro guarda el hash del anterior, como cadena, para que el dashboard muestre "Auditoría alterada" si alguien borra o cambia algo desde la consola. No se activa TTL en estas tablas (se guardan siempre); las lecturas de sensores sí podrían archivarse en S3 y el Edge solo limpia lo ya confirmado en la nube. Límite en Learner Lab: todos usan LabRole y no se puede crear una regla IAM que niegue borrar; en una cuenta real se sumaría esa regla y copias en S3 con bloqueo (Object Lock).
- [ ] Ideas de históricos en evaluación (comparación por estaciones, análisis por hora/dispositivo): ver `docs/notas-de-avance.md`.

---

## 3. Requisitos y Restricciones del Proyecto

| Requisito / Restricción | Motivo / Contexto | Solución Adoptada |
| :--- | :--- | :--- |
| **AWS Academy Learner Lab** | Presupuesto estricto de **\$50 USD** por lab (el contador se actualiza cada 8 a 12 h; al agotarse se desactiva la cuenta y se pierde todo, como el 12/12); servicios con costo por hora agotan el crédito. | DynamoDB on-demand (costo ~\$0), RDS `db.t3.micro` Single-AZ apagado fuera de pruebas, sin NAT Gateway. La VPN y el endpoint de API privada tienen costo por hora: se levantan para pruebas y demo (ver `infrastructure/README.md`). |
| **Empresa Real, Datos Ficticios** | Se utiliza a Induplac como caso de estudio real, pero por ética y confidencialidad no se accede a sus sistemas internos. | Simulación en Wokwi y generadores de datos ficticios coherentes con los órdenes de magnitud de la industria. A la nube no sube ningún dato que identifique a la organización real o a personas. |
| **Resiliencia ante Fallas de Internet** | En faenas industriales los cortes de enlace son frecuentes; la planta no puede parar ni quedarse a ciegas. | El Edge guarda, agrega, alerta y sirve el dashboard de planta. Sin internet la planta funciona **igual que online**. |
| **Ley 19.628 de Protección de Datos (Chile)** | El sistema mide Horas Hombre (HH); registrar nombres o RUTs de operarios vulnera la normativa de privacidad laboral. | **Anonimización total:** HH solo como contadores agregados por turno y horas sin incidentes. |
| **Cero Puertos Expuestos en Planta** | Abrir puertos hacia la red interna de una fábrica es una vulnerabilidad crítica. | Firewall con solo tráfico de salida (*Stateful Egress*) y conexión hacia AWS por túnel VPN IPsec iniciado desde la planta. |
| **Cambios solo por personal autorizado** | Modificar umbrales, usuarios o configuración tiene impacto operacional. | Autenticación con **MFA (TOTP, Microsoft Authenticator)** obligatoria para los roles con permisos de escritura. |

---

## 4. Decisiones de Arquitectura y Razones de Diseño

> Registro formal en `docs/decisiones-tecnicas.md` (ADR-01 a ADR-10).

### 4.1. Arquitectura Híbrida vs. 100% Cloud Pura
* **Idea descartada:** Enviar datos directamente de los ESP32 a endpoints públicos en la nube de AWS.
* **Por qué se descartó:** Si se corta la conexión a Internet, los sensores no tienen dónde enviar datos, el personal en faena pierde la visualización y se pierden métricas.
* **Decisión tomada:** Gateway Edge local (Raspberry Pi) con SQLite. El Edge es el buffer de supervivencia, el agregador, el motor de alertas local y el servidor del dashboard de planta.
* **En el prototipo (2026-11-18):** todo funciona en el Learner Lab, sin depender del PC de nadie. Cada sede tiene su Edge en una **EC2 Ubuntu** (`edge-planta` y `edge-oficinas`) que hace el papel de la Raspberry Pi, corriendo como servicio `induplac-edge` instalado con Ansible. El Edge del PC de Abraham queda solo como respaldo y nunca corre a la vez. La Raspberry Pi (con su RTC, §4.9) sigue siendo el diseño para la implementación real en Induplac.

### 4.2. Regla General: el Edge filtra, guarda y agrega; AWS consolida, compara y decide
* **Local (Edge Gateway + SQLite):** lecturas crudas recientes (cada 5 s), validación, cálculo de intervalos de 15 min, buffer offline, alertas locales y dashboard de planta.
* **Backend (AWS):** histórico de intervalos, cálculo de alertas, inventario de dispositivos, usuarios y roles, vista consolidada de ambas sedes.
* **Qué sube a AWS:** solo datos **agregados y validados**, nunca la lectura cruda:
  - Consumo: promedios de electricidad y agua **cada 15 minutos**.
  - Producción: tableros fabricados en el mes y acumulado anual.
  - Seguridad: horas-hombre sin incidentes.
  - Ambiental: índice UV (máximo del intervalo y del día).

### 4.3. Protocolo por Tramo
| Tramo | Protocolo | Motivo |
| :--- | :--- | :--- |
| ESP32 → Edge Gateway | MQTT sobre TLS (MQTTS, 8883) | Liviano, pensado para dispositivos con pocos recursos. |
| Edge Gateway → AWS | **Diseño:** HTTPS/REST contra **API Gateway privada**, dentro del túnel VPN IPsec. **Prototipo:** HTTPS contra la API Gateway pública con clave de ingesta (§4.7). | Diseño: cifrado en Capa 3 + Capa 7 y la ingesta no se expone a Internet. Prototipo: cifrado TLS. |
| Dashboard → Backend | HTTPS/REST | Planta: API local del Edge. Gerencia: API pública de consulta con autenticación Cognito. |

### 4.4. Persistencia Políglota (SQLite + DynamoDB + RDS)
* **SQLite (Edge):** crudo reciente, intervalos pendientes de sincronizar, alertas locales y réplica de intervalos para el dashboard offline.
* **DynamoDB:** serie de tiempo de intervalos de 15 min por local y variable, y **alertas**.
* **RDS PostgreSQL:** **configuración**: permisos por usuario (enlazados al usuario de Cognito), umbrales y catálogo de locales/dispositivos. Históricos agregados para reportes, a futuro.
* **Umbrales (decisión 2026-11-03):** RDS es la fuente y ahí se editan (vía `induplac-config`). Al guardar, se copian a la tabla DynamoDB `induplac-umbrales`, que es la que lee `induplac-api` para las alertas, porque está fuera de la VPC. Si RDS está apagado, las alertas siguen con la última copia. `induplac-config` llega a DynamoDB por un punto de enlace Gateway de la VPC, que es gratis.
* **Cognito:** cuentas, claves temporales y MFA.
* **Cambio del 2026-10-19:** las alertas pasaron de RDS a DynamoDB para que se sigan guardando aunque RDS esté apagado (RDS se enciende solo para configurar y para la demo).
* **Por qué dos bases en la nube (no por volumen):** DynamoDB on-demand cuesta ~\$0 y está siempre disponible, por lo que se puede **apagar RDS sin cortar la ingesta**; además, Lambda escribe en DynamoDB por API HTTP sin agotar conexiones, mientras que RDS necesita JOINs e integridad para RBAC y reportes. Alternativa evaluada: solo PostgreSQL (+ TimescaleDB), más simple pero pierde esas dos ventajas.

### 4.5. Alertas en Dos Niveles
* **Lambda (AWS):** evalúa cada intervalo nuevo, registra la alerta en DynamoDB y el dashboard la destaca en rojo.
* **Edge (local):** evalúa las mismas reglas sobre los mismos intervalos para que la planta tenga alertas **también sin internet**.
* **Sin duplicados:** cada alerta se identifica por `local + variable + inicio_intervalo`; si el Edge la generó offline y luego Lambda evalúa el mismo intervalo, se actualiza la misma alerta en vez de crear otra.

### 4.6. Almacenamiento en Edge vs. MicroSD en cada ESP32
* **Idea descartada:** Eliminar la Raspberry Pi y colocarle un módulo MicroSD a cada ESP32 (mantención inviable, desgaste y corrupción de tarjetas, el ESP32 no puede levantar VPN ni servir el dashboard).
* **Decisión tomada:** **Buffer en dos niveles:** Ring Buffer en RAM del ESP32 (~1.500 muestras ≈ 2 horas) + SQLite en la Raspberry Pi.

### 4.7. VPN Site-to-Site (solo diseño)
* **Decisión:** Túnel **VPN Site-to-Site (IPsec IKEv2, AES-256)** real entre cada Edge (strongSwan como Customer Gateway) y el Virtual Private Gateway de la VPC. La ingesta usa una **API Gateway privada** alcanzable solo desde la VPC mediante un **VPC Interface Endpoint (execute-api)**, de modo que el tráfico del Edge nunca sale por Internet público.
* **Costo:** la conexión VPN y el endpoint de interfaz se cobran por hora (detalle en `infrastructure/README.md`).
* **Alcance en el MVP (2026-10-14):** la VPN queda **documentada como diseño y no se demuestra**, porque no hay certeza de que el Learner Lab la permita. En el prototipo, el Edge sincroniza por **HTTPS contra una API Gateway pública** con una **clave de ingesta** compartida (cabecera `x-induplac-key`), porque el Learner Lab no permite crear usuarios ni roles IAM.

### 4.8. Autenticación con MFA y permisos por usuario
* **Decisión:** Amazon Cognito con **MFA TOTP** (compatible con Microsoft Authenticator), **obligatorio para todo usuario con algún permiso de modificación** (reconocer alertas, umbrales o usuarios). Quien solo consulta inicia sesión sin MFA.
* **Login obligatorio para ver (2026-10-16):** el dashboard siempre pide usuario y contraseña, con o sin internet.
* **Cuentas (2026-10-16):** el Administrador crea la cuenta con una clave temporal; en el primer login el usuario la cambia por una personal que nadie puede ver (solo hash). Si la olvida, el Administrador la resetea.
* **Permisos por usuario (2026-10-16):** el rol es una plantilla; al crear la cuenta el Administrador marca o desmarca qué puede ver y modificar. Detalle en `docs/api-dashboard.md` §6.
* **Estado (2026-10-21):** el dashboard en la nube **usa Cognito** (`VITE_AUTH=cognito`): clave temporal, cambio obligatorio y MFA TOTP con Microsoft Authenticator, probados con las cuentas del equipo. Los permisos salen del **grupo de Cognito** (`administrador`, `jefe`, `operario`) con las mismas plantillas de §8.3 (*reemplazado el 02/11 por los 4 grupos de la línea siguiente*). En Cognito el MFA quedó **obligatorio para todos** (configuración del user pool). Pendiente: que la API valide el token.
* **Roles por sede (2026-11-02, tarea 26):** 4 grupos en Cognito: `admin-general`, `admin-sede`, `jefe` y `operario`. El **grupo dice qué puede hacer** y el atributo **`custom:sede` dice dónde** (`planta`, `oficinas` o `todas`). El dashboard los traduce a `local1`/`local2`, que siguen siendo los nombres internos en RDS y el Edge. `custom:sede` es de solo lectura para el app client: el usuario no puede cambiarse de sede. Una cuenta sin grupo o sin sede válida no entra. **MFA (2026-11-02, tarea 31):** obligatorio para jefes y admins, opcional para operarios. Como Cognito no permite pedirlo según el grupo, el user pool queda en *Opcional* y el dashboard obliga el registro a jefes y admins. El grupo `administrador` se borró el 02/11; el dashboard aún lo acepta por compatibilidad (se puede quitar del código más adelante).
* **Sin internet (aprobado 2026-10-14):** la planta sigue viendo el dashboard y puede reconocer alertas con un login local en el Edge; los cambios de configuración (umbrales, usuarios) requieren conexión y MFA. Ver `docs/ciberseguridad.md`.

### 4.9. Hora sincronizada sin depender de internet (2026-10-16)
* **Problema:** la Raspberry Pi no tiene pila de reloj. Tras un corte de luz sin internet arranca con la hora equivocada y todas las lecturas, intervalos y alertas quedarían con fechas malas. El router de la planta tampoco guarda la hora.
* **Decisión:** módulo **RTC DS3231** (reloj con pila) en cada Raspberry Pi + `chrony`:
  - **Con internet:** la Pi sincroniza con NTP público (`pool.ntp.org`) y corrige el RTC.
  - **Sin internet o tras un corte de luz:** la Pi arranca con la hora del RTC.
  - **La Pi es el servidor NTP de la planta:** los ESP32 toman la hora desde la Pi (UDP 123), no desde internet. Todos los equipos de la sede comparten la misma hora aunque se caiga la fibra.
* **Red:** permitir NTP (UDP 123) desde la VLAN IoT hacia la Pi.
* **Prototipo:** no aplica (el ESP32 en Wokwi toma la hora de internet por `Wokwi-GUEST`). Queda como diseño, igual que la VPN.
* **Dashboard:** guarda y recibe todo en UTC y muestra siempre la hora de Chile (`America/Santiago`), con el cambio de horario automático. Ver ADR-10.

---

## 5. Puntos Discutidos Pendientes de Decisión Definitiva

1. **Broker MQTT para la simulación: EMQX Serverless (decidido 2026-10-14).** HiveMQ Cloud se descartó porque su plan gratuito permanente fue retirado (solo prueba de 15 días). EMQX Serverless es gratis, usa TLS (8883 MQTT, 8084 WebSocket) y se configura con *spend limit* 0 para no generar cobros. En el diseño real el broker vive en la Raspberry Pi (Mosquitto); en la simulación va en la nube porque el ESP32 en Wokwi web sale por `Wokwi-GUEST` y no alcanza la red local.
2. ~~Verificar Cognito con MFA en el Learner Lab~~ **Resuelto el 2026-10-20:** funciona (solo MFA por app; SMS no disponible en el Learner Lab).
3. **RDS vuelve al MVP (2026-10-19):** solo con configuración y encendido para configurar y para la demo; las alertas quedan en DynamoDB.

> Resueltos el 2026-10-14: demo **100 % en Wokwi**; acciones offline aprobadas (reconocer alertas con login local; umbrales y usuarios solo online con MFA); umbrales de agua definidos (§8.2); **VPN solo como diseño**: no se demuestra y la ingesta de la demo va por HTTPS a una API Gateway pública con credenciales de mínimo privilegio.
> Resueltos el 2026-10-08: proveedor de autenticación (Cognito + MFA para roles con escritura), comportamiento offline del dashboard (igual que online), alertas offline (Edge + Lambda) y VPN (real).

---

## 6. Estado Actual vs. Lo que Falta para la Versión 1.0 (MVP)

```text
DISEÑADO Y DOCUMENTADO:
├── [OK] Arquitectura Híbrida y Modelo de Estados
├── [OK] Decisiones Cloud del equipo (agregación 15 min, alertas, RBAC + MFA)
├── [OK] Estrategia de Ciberseguridad en 5 Capas (STRIDE + RBAC + MFA + Ley 19.628)
├── [OK] Topología de Red (VLANs IoT y de operarios, VPN Site-to-Site, VPC, API privada, Security Groups)
├── [OK] Persistencia Políglota (SQLite + DynamoDB + RDS PostgreSQL)
├── [OK] Especificación del Modo Offline y Retención
└── [OK] Estructura limpia del repositorio Git con convenciones profesionales

MVP EJECUTABLE (al 2026-11-14):
├── [OK] Dashboard en 'dashboard/' (React + Vite + Tailwind), publicado en S3
├── [OK] ESP32 en Wokwi en 'simulation/wokwi-local1/' publicando al broker EMQX
├── [OK] Agente Edge en 'edge/' (MQTT -> SQLite -> 15 min -> alertas offline -> sync)
├── [OK] Backend AWS en 'backend/' (API Gateway, Lambdas, DynamoDB, RDS)
├── [OK] Cognito con MFA probado en el Learner Lab
├── [OK] Dashboard con login de Cognito y MFA (publicado en S3)
├── [OK, tarea 20] Validar el token de Cognito en la API
├── [OK, 18/11] Edge como servicio en 2 EC2 del lab (una por sede), instalado con Ansible
├── [OK, 25/11] MVP presentado (pauta en pauta-mvp.md)
├── [OK, tarea 21] induplac-api lee los umbrales de la copia en DynamoDB (RDS manda; valores por defecto si no hay copia)
├── [OK, tarea 30] Dashboard con 7 pantallas por rol y sede (04/11)
├── [OK, tarea 32] CI con DevSecOps y main protegida (13/11)
├── [OK, tarea 58] App para celular (PWA): el dashboard de la nube se instala como app (05/12)
├── [OK, tarea 59] App: barra de pestañas, resumen rápido por sede y tarjetas en 2 columnas en el celular (11/12)
├── [OK, tarea 62] App: link para instalar (#instalar, con QR) y ajustes para iPhone (11/12)
├── [OK, tarea 66] Edge ↔ nube se respaldan: un Edge nuevo se restaura solo desde la nube (GET /edge/historia) y el Edge reenvía su historia a una nube restaurada (recuperar.py) (12/12)
├── [OK, tarea 67] Sesión recordada en el celular: refresh token de Cognito (30 días, 7 para admins), renovación automática y Salir con RevokeToken (12/12)
├── [OK, tarea 65] Respaldo diario de la nube a us-west-2 (Lambda induplac-respaldo + restaurar_respaldo.py) y PITR en todas las tablas (12/12)
├── [OK, tarea 68] CloudFormation en 'infra/': toda la nube se recrea con un comando (12/12, tras perder el lab de Felipe)
├── [OK, tareas 60 y 61] App: avisos al celular (Web Push) de alertas nuevas y de sede sin conexión/de vuelta: Lambda induplac-avisos + EventBridge cada 5 min (12/12)
├── [EN CURSO, tarea 44] El Edge descarga los umbrales de la nube al sincronizar
├── [OK, tarea 29] Auditoría local en SQLite que se sube al reconectar (con pruebas automáticas; sin prueba de punta a punta registrada)
├── [OK, tarea 23] Wokwi de Oficinas (Sebastián)
└── [DISEÑO] VPN Site-to-Site + API Gateway privada, VLANs y RTC (documentados, no se demuestran)
```

---

## 7. Roadmap y Próximos Pasos Priorizados

> **Estado al 2026-12-01:** pasos 1 a 4 funcionando y el MVP **presentado el 25/11** ([`pauta-mvp.md`](pauta-mvp.md)). Desde el 18/11 el Edge corre en 2 EC2 del lab (una por sede). MFA por rol (31) y token en la API (20) listos. El paso 5 queda como diseño. Siguientes: umbrales en el Edge (44), auditoría local (29), Wokwi de Oficinas alineado con el repo (23 y 53) y el **examen del 16/12**, que reutiliza la pauta del MVP.
>
> *Antes (2026-11-14): pasos 1 a 4 funcionando (demo del 21/10) y umbrales desde RDS listos (tarea 21).*

```mermaid
flowchart LR
    P1["Paso 1: Dashboard React<br/>(Monitor por sede, KPIs,<br/>alertas y simulador de fallas)"] --> P2["Paso 2: Código ESP32 Wokwi<br/>(Telemetría C++ por MQTT)"]
    P2 --> P3["Paso 3: Agente Edge en Python<br/>(SQLite, agregación 15 min,<br/>alertas locales y sync)"]
    P3 --> P4["Paso 4: Backend AWS<br/>(Lambda + DynamoDB + RDS<br/>+ Cognito MFA)"]
    P4 --> P5["Paso 5: VPN Site-to-Site<br/>+ API Gateway privada"]
```

1. **Paso 1 (Prioridad Máxima) — Dashboard Web (React):** monitor por sede, tarjetas (Energía, Agua, UV, HH, Producción), comparación contra promedio histórico, alertas en rojo, selector de períodos y el panel de simulación (`Simular Corte de Red`, `Inyectar Alerta`).
2. **Paso 2 — ESP32 en Wokwi:** sketch C++ con lectura de sensores virtuales, NTP y publicación JSON por MQTT.
3. **Paso 3 — Agente Edge Gateway:** `edge_gateway.py` que consume MQTT, guarda crudo, calcula intervalos de 15 min, evalúa alertas, sirve el dashboard y sincroniza.
4. **Paso 4 — Backend AWS:** Lambda de ingesta y alertas, DynamoDB, RDS, API de consulta y Cognito con MFA.
5. **Paso 5 — Conectividad:** VPN Site-to-Site y API Gateway privada con VPC Endpoint.

---

## 8. Detalles y Casos de Uso Clave

### 8.1. El Caso de Demostración para el Profesor Marco Antonio Perelli
La evaluación se gana demostrando la **resiliencia híbrida en vivo**:
> **El "Showcase" de la presentación:**
> 1. El sistema opera normalmente en `🟢 ONLINE`.
> 2. Se corta la red: el dashboard de planta sigue mostrando datos **en tiempo real** desde la Raspberry Pi y solo cambia el indicador a `🔴 OFFLINE`.
> 3. Se inyecta un UV alto: **la alerta aparece igual**, generada por el Edge.
> 4. Los intervalos de 15 min y las alertas se acumulan en SQLite (`is_synced = 0`).
> 5. Se reconecta la red: la interfaz muestra `🟡 SINCRONIZANDO (XX pendientes)`.
> 6. Los intervalos suben a AWS (en el prototipo por HTTPS; en el diseño, por la VPN), la alerta generada offline aparece en el dashboard de gerencia **sin duplicarse** y la interfaz vuelve a `🟢 ONLINE` **sin haber perdido ni un solo dato**.

### 8.2. Variables, Reglas de Alerta y Colores
- **Energía Eléctrica (kW / kWh):**
  - Alerta 🔴 si el consumo horario supera en **20 % el promedio de las últimas 4 semanas en ese mismo horario**.
  - Mientras no existan 4 semanas de historia se usa el umbral fijo de respaldo: normal < 45 kW (`Verde`), advertencia 45–55 kW (`Amarillo`), crítico > 55 kW (`Rojo`).
- **Consumo de Agua (m³):** umbral diario por local (tabla `umbrales_alerta`, valores ficticios de referencia):

  | Local | Consumo normal (día hábil) | 🟡 Advertencia | 🔴 Alerta | Posible fuga (22:00–06:00 o fin de semana) |
  | :--- | :---: | :---: | :---: | :--- |
  | **Local 1 (Planta)** | ~10 m³/día | > 12 m³/día | > 14 m³/día | Caudal > 0,3 m³/h sostenido por 1 hora |
  | **Local 2 (Oficinas)** | ~1,5 m³/día | > 2 m³/día | > 2,5 m³/día | Caudal > 0,05 m³/h sostenido por 1 hora |

  *Base del cálculo:* planta ≈ 40 personas × 80 L + lavado y procesos ≈ 10 m³/día; oficinas ≈ 20 personas × 50 L + aseo ≈ 1,5 m³/día. Las alertas se ponen ~40 % sobre lo normal. La regla de fuga detecta consumo cuando no debería haberlo.
- **Radiación Solar (Índice UV, escala 1 a 12):** alerta 🔴 con **valor 8 o superior** (riesgo para personal en exteriores). Entre 6 y 7,9 se muestra en amarillo como recomendación de protector y sombra.
- **Horas Hombre (HH):** contador de horas sin incidentes con tiempo perdido.
- **Producción:** tableros fabricados en el mes y acumulado anual.
- Correo/Telegram para alertas: mejora futura, fuera del MVP.

### 8.3. Roles (plantillas de permisos)
Desde 2026-10-16 el rol es una **plantilla**: el Administrador puede ajustar los permisos de cada usuario al crear su cuenta (`docs/api-dashboard.md` §6.4). El MFA depende de los permisos, no del rol.

| Rol (plantilla) | Acceso por defecto | MFA |
| :--- | :--- | :---: |
| **Operario** | Indicadores y alertas de su propia sede (solo lectura) | No (salvo que se le den permisos de modificación) |
| **Jefe de Mantenimiento/Operaciones** | Ambas sedes, histórico, vista general y reconocer alertas | Sí |
| **Administrador** | Acceso total: usuarios, permisos, configuración y umbrales | Sí |
