<div align="center">

# 🏭 Induplac IoT

## Plataforma IoT para el monitoreo energético y operacional

### *Datos que permiten visualizar, comparar y anticipar.*

<br>

![Estado](https://img.shields.io/badge/Estado-MVP%20funcionando-brightgreen)
[![CI](https://github.com/Aburahamu20/Induplac/actions/workflows/ci.yml/badge.svg)](https://github.com/Aburahamu20/Induplac/actions/workflows/ci.yml)
![Fase](https://img.shields.io/badge/Fase-Nota%203-blue)
![Asignatura](https://img.shields.io/badge/Asignatura-Problemáticas%20Globales%20y%20Prototipado-purple)
![IoT](https://img.shields.io/badge/IoT-ESP32-green)
![Cloud](https://img.shields.io/badge/Cloud-AWS-orange)
![Arquitectura](https://img.shields.io/badge/Arquitectura-Híbrida-informational)

</div>

---

> 🧭 **¿Te perdiste cambios o no manejas algún tema?** Lee la **[Guía del Equipo](docs/GUIA-EQUIPO.md)**: explica todo el proyecto en simple y trae las preguntas típicas del profe con cómo responderlas.
>
> 📌 La versión vigente de las decisiones está en **[docs/CONTEXTO.md](docs/CONTEXTO.md)**. Si algo de este README no coincide, manda CONTEXTO.
>
> 🎓 **Entrega del MVP presentada el 25/11/2026.** Pauta, criterios y quién hizo qué en **[docs/pauta-mvp.md](docs/pauta-mvp.md)**. **Examen final presentado el 16/12/2026: nota 7,0.** Proyecto terminado (ver §25).
>
> 🚧 **¿Vas a trabajar en algo?** Revisa y reserva la tarea en **[docs/EN-CURSO.md](docs/EN-CURSO.md)** antes de empezar, para no rehacer trabajo de otro. `main` está protegida: todo entra por rama + Pull Request con el CI en verde. Las IA deben seguir **[AGENTS.md](AGENTS.md)**.

---

## 📋 Información del proyecto

| Información | Detalle |
|---|---|
| **Proyecto** | Induplac IoT |
| **Asignatura** | Problemáticas Globales y Prototipado |
| **Sección** | 002V |
| **Docente** | Marco Antonio Perelli |
| **Institución** | Duoc UC |
| **Fase** | ✅ Terminado · MVP entregado el 25/11/2026 · examen final el 16/12/2026 (nota 7,0) |
| **Contexto** | Empresa real |
| **Datos utilizados** | Ficticios |
| **Arquitectura** | IoT + Edge + Cloud |
| **Conectividad** | Online + Offline |
| **Simulación** | Wokwi (demo 100 % en Wokwi, decidido el 2026-10-14) |

### 👥 Equipo

| Integrante | Rol | Rol Scrum |
|---|---|---|
| Abraham Castro Romero | Jefe de proyecto, integración y desarrollo (broker, Edge y dashboard) | **Product Owner** |
| Sebastián Fuentes Cortés | IoT y simulación (ESP32 en Wokwi) | Equipo de desarrollo |
| Lisandra González Hernández | Pruebas del Edge y modo offline | Equipo de desarrollo |
| Felipe Murúa Lobos | Cloud, backend y ciberseguridad (AWS) | Equipo de desarrollo |
| Bárbara Saavedra Fernández | Planificación y frontend | **Scrum Master** |

Responsabilidades, fortalezas, matriz RACI y Carta Gantt en [`docs/roles-raci-gantt.md`](docs/roles-raci-gantt.md).

---

## 🚀 Probar el prototipo

```text
Wokwi (ESP32) ──MQTTS──► EMQX ──► Edge (Python + SQLite) ──HTTPS──► AWS ──► Dashboard (S3)
```

| Parte | Cómo | Guía |
|---|---|---|
| **ESP32** | Abrir un proyecto en Wokwi por sede con los archivos de `simulation/wokwi-local1/` (Planta) y `simulation/wokwi-local2/` (Oficinas) y darle *Play* | [Planta](simulation/wokwi-local1/README.md) · [Oficinas](simulation/wokwi-local2/README.md) |
| **Edge** | En el lab: ya corre solo en las 2 EC2 (una por sede), instalado con `ansible-playbook edge-baseline.yml -e @secretos.yml`. Para desarrollo en un PC: `cd edge` → copiar `.env.example` a `.env` → `py edge_gateway.py` (sin Wokwi: `py simular_esp32.py`) | [Ansible §4b](ansible/README.md) · [README](edge/README.md) |
| **Backend AWS** | API Gateway + Lambdas + DynamoDB + RDS en el Learner Lab. **Se crea entero con un comando** en AWS CloudShell: `bash infra/desplegar.sh` (CloudFormation). Prueba: `curl <API>/health` | [infra](infra/README.md) · [backend](backend/README.md) |
| **Dashboard** | `cd dashboard` → `npm install` → `npm run dev` (o el build publicado en S3) | `dashboard/.env.example` |
| **Pruebas automáticas** | `cd edge` → `py -m unittest discover -s tests -v` (también corren solas en cada PR, junto con los controles de seguridad) | [DevOps](docs/devops.md) |

> Las claves (broker, ingesta, RDS) **no están en el repositorio**: van en archivos `.env` locales o en variables de AWS y GitHub.

## 📚 Documentación

| Tema | Documento |
|---|---|
| **Pauta de la entrega del MVP: criterios, reparto y fechas** | [`docs/pauta-mvp.md`](docs/pauta-mvp.md) |
| **Guion de la demo en vivo** | [`docs/mvp/guion-demo.md`](docs/mvp/guion-demo.md) |
| Decisiones vigentes (fuente de verdad) | [`docs/CONTEXTO.md`](docs/CONTEXTO.md) |
| El proyecto explicado en simple | [`docs/GUIA-EQUIPO.md`](docs/GUIA-EQUIPO.md) |
| Decisiones técnicas (ADR-01 a ADR-10) | [`docs/decisiones-tecnicas.md`](docs/decisiones-tecnicas.md) |
| Contrato dashboard ↔ API | [`docs/api-dashboard.md`](docs/api-dashboard.md) |
| Arquitectura cliente-servidor y demo de la API REST | [`docs/mvp/api-rest.md`](docs/mvp/api-rest.md) |
| 5 Porqués y evolución del MVP (criterio 1) | [`docs/mvp/5-porques.md`](docs/mvp/5-porques.md) |
| Diagrama de Ishikawa (criterio 8) | [`docs/mvp/ishikawa.md`](docs/mvp/ishikawa.md) |
| PRINCE2 aplicado a Induplac: etapas, roles y sistema de calidad (criterio 8) | [`docs/mvp/prince2.md`](docs/mvp/prince2.md) |
| Transferencia tecnológica: del MVP a Induplac (criterio 6) | [`docs/mvp/transferencia-tecnologica.md`](docs/mvp/transferencia-tecnologica.md) |
| Carpeta de evidencias (índice por criterio) | [`docs/mvp/evidencias.md`](docs/mvp/evidencias.md) |
| Backend: los 5 pasos de un dato y por qué Lambda | [`docs/mvp/backend.md`](docs/mvp/backend.md) |
| Broker MQTT | [`docs/broker-mqtt.md`](docs/broker-mqtt.md) |
| Modo offline y sincronización | [`docs/modo-offline.md`](docs/modo-offline.md) |
| Ciberseguridad (5 capas) | [`docs/ciberseguridad.md`](docs/ciberseguridad.md) |
| **Continuidad: ¿qué pasa si Induplac no está? (respaldo, recuperación, caso real del 12/12)** | [`docs/continuidad.md`](docs/continuidad.md) |
| **La nube con un comando (CloudFormation)** | [`infra/README.md`](infra/README.md) |
| Redes, VPC y costos | [`infrastructure/README.md`](infrastructure/README.md) |
| Roles, RACI y Gantt | [`docs/roles-raci-gantt.md`](docs/roles-raci-gantt.md) · [Excel](docs/planificacion/Induplac_Roles_Equipo.xlsx) |
| Scrum y PMI | [`docs/scrum-pmi.md`](docs/scrum-pmi.md) |
| Modelo Cloud y tecnologías | [`docs/cloud-tecnologias.md`](docs/cloud-tecnologias.md) |
| Pipeline DevOps y DevSecOps (CI, seguridad, quality gate, despliegue) | [`docs/devops.md`](docs/devops.md) |
| Conclusiones y defensa | [`docs/conclusiones.md`](docs/conclusiones.md) |
| Pauta de la entrega anterior y su estado | [`docs/pauta-entrega.md`](docs/pauta-entrega.md) |
| Tablero de tareas · bitácora | [`docs/EN-CURSO.md`](docs/EN-CURSO.md) · [`docs/notas-de-avance.md`](docs/notas-de-avance.md) |

---

# 📖 1. Sobre el proyecto

**Induplac IoT** es una propuesta de plataforma para centralizar información energética y operacional de dos locales de una empresa, permitiendo visualizar el estado actual, detectar situaciones anómalas y comparar el comportamiento histórico.

El proyecto utiliza a **Induplac como empresa real de referencia**, pero durante esta etapa se trabajará exclusivamente con **datos ficticios y simulados**.

El objetivo del prototipo es demostrar cómo una arquitectura IoT podría recopilar información desde distintos puntos, procesarla localmente, almacenarla y finalmente visualizarla mediante dashboards.

> ⚠️ Este proyecto no representa datos reales de Induplac ni implica acceso a sus sistemas internos. Los datos utilizados durante el desarrollo y demostración son ficticios.

---

# 🎯 2. Objetivo

Desarrollar un prototipo de plataforma IoT capaz de centralizar información energética y operacional de **dos locales**, permitiendo:

- Monitorear el consumo eléctrico.
- Monitorear el consumo de agua.
- Visualizar producción.
- Visualizar horas sin incidentes (HH).
- Visualizar índice UV.
- Detectar condiciones que requieran atención.
- Comparar períodos históricos.
- Visualizar información de cada local.
- Obtener una visión general mediante un dashboard de auditoría.
- Mantener funcionamiento básico ante una pérdida de conexión a Internet.
- Sincronizar los datos almacenados localmente cuando vuelva la conectividad.

---

# 🌐 3. Problema

La información energética y operacional puede encontrarse distribuida en diferentes fuentes, dificultando obtener una visión rápida del estado de una instalación.

La propuesta busca centralizar estas variables en una plataforma que permita responder preguntas como:

> **¿Cómo está funcionando actualmente cada local?**

> **¿El consumo está aumentando respecto al período anterior?**

> **¿Existe alguna condición que requiera atención?**

> **¿Cómo se está comportando un local respecto a otro?**

> **¿Qué ocurrió durante la última semana o mes?**

---

# 💡 4. Solución propuesta

La solución utiliza una arquitectura híbrida compuesta por:

```text
Sensores / Simulación
        ↓
      ESP32
        ↓
       MQTT
        ↓
   Edge / Gateway
        ↓
      SQLite
        ↓
 ┌──────┴──────┐
 │             │
Internet     Sin Internet
 │             │
 ▼             ▼
AWS           SQLite
 │             │
 └──────┬──────┘
        ↓
   Sincronización
        ↓
    Dashboards
```

La arquitectura está diseñada para que el sistema pueda continuar recopilando información aunque exista una interrupción temporal de Internet.

---

# 🏗️ 5. Arquitectura general

```mermaid
flowchart TB

    subgraph LOCAL1["🏭 LOCAL 1"]
        S1["Sensores / Simulación"]
        E1["ESP32"]
        S1 --> E1
    end

    subgraph LOCAL2["🏭 LOCAL 2"]
        S2["Sensores / Simulación"]
        E2["ESP32"]
        S2 --> E2
    end

    E1 --> M["MQTT"]
    E2 --> M

    M --> EDGE["🖥️ EDGE / GATEWAY"]

    EDGE --> DBLOCAL["SQLite<br/>Almacenamiento local"]

    EDGE --> NET{"¿Internet disponible?"}

    NET -->|Sí| CLOUD["☁️ AWS / Cloud"]
    NET -->|No| OFF["🟠 Modo Offline"]

    OFF --> DBLOCAL

    CLOUD --> API["API / Servicios"]
    API --> DB["Base de datos central"]

    DBLOCAL --> SYNC["🔄 Sincronización"]
    SYNC --> CLOUD

    DB --> DASH["📊 Dashboards"]
    DBLOCAL --> DASH

    DASH --> D1["Dashboard Local 1"]
    DASH --> D2["Dashboard Local 2"]
    DASH --> DG["Dashboard General / Auditoría"]
```

---

# 🔄 6. Flujo de datos

## 🟢 Modo Online

Cuando existe conexión a Internet:

```text
ESP32
  ↓
MQTT
  ↓
Edge
  ↓
SQLite local
  ↓
AWS
  ↓
Base de datos
  ↓
Dashboard
```

El Edge conserva una copia local del dato antes de enviarlo a la nube.

---

## 🔴 Modo Offline

Si se pierde Internet:

```text
ESP32
  ↓
MQTT
  ↓
Edge
  ↓
SQLite
  ↓
Dashboard local
```

Los datos se mantienen localmente hasta que pueda volver a establecerse la conexión.

---

## 🟡 Sincronización

Cuando vuelve Internet:

```text
Internet vuelve
      ↓
Edge detecta conexión
      ↓
SINCRONIZANDO
      ↓
Obtiene registros pendientes
      ↓
Envía información a AWS
      ↓
AWS confirma recepción
      ↓
Registros marcados como sincronizados
      ↓
ONLINE
```

### Estados del sistema

| Estado | Significado |
|---|---|
| 🟢 **ONLINE** | Sistema conectado y sincronizado (pendientes = 0) |
| 🔴 **OFFLINE** | Sin conexión con AWS: el Edge sigue guardando y alertando en local |
| 🟡 **SINCRONIZANDO** | Subiendo los intervalos y alertas pendientes, sin duplicar |

---

# 📊 7. Variables monitoreadas

| Variable | Descripción |
|---|---|
| ⚡ **Electricidad** | Consumo energético |
| 💧 **Agua** | Consumo de agua |
| 🏭 **Producción** | Indicadores de producción |
| 🦺 **HH** | Horas sin incidentes |
| ☀️ **UV** | Índice UV y condición de riesgo |

Los datos de electricidad y agua están planteados con una frecuencia de medición de 15 minutos, mientras que los indicadores operacionales se consideran de actualización diaria.

---

# 🚨 8. Sistema de alertas

## ⚡ Electricidad

Se considera una condición de alerta cuando el consumo horario supera en más de un **20 %** el promedio correspondiente de las cuatro semanas anteriores **en el mismo horario**.

Mientras no existan 4 semanas de historia se usa un umbral fijo de respaldo: normal < 45 kW, advertencia 45–55 kW, crítico > 55 kW.

```text
Consumo actual
      ↓
Comparar con histórico
      ↓
¿Supera +20%?
   ↙       ↘
 NO        SÍ
 ↓          ↓
Normal    ⚠ ALERTA
```

## 💧 Agua

Umbral diario por local (valores ficticios de referencia, definidos el 2026-10-14):

| Local | Normal (día hábil) | 🟡 Advertencia | 🔴 Alerta | Posible fuga (22:00–06:00 o fin de semana) |
| :--- | :---: | :---: | :---: | :--- |
| **Local 1 (Planta)** | ~10 m³/día | > 12 m³/día | > 14 m³/día | Caudal > 0,3 m³/h sostenido 1 hora |
| **Local 2 (Oficinas)** | ~1,5 m³/día | > 2 m³/día | > 2,5 m³/día | Caudal > 0,05 m³/h sostenido 1 hora |

## ☀️ UV

Un índice UV de **8 o superior** se considera una condición de riesgo para personal expuesto al exterior. Entre 6 y 7,9 se muestra en amarillo como recomendación de protector y sombra.

> Las alertas se evalúan en **dos niveles** (ADR-06): en el Edge, para que la planta reciba alertas también sin internet, y en AWS (Lambda). Cada alerta se identifica por `local + variable + inicio_intervalo`, así nunca se duplica.

---

# 🖥️ 9. Dashboard (panel tipo app)

El dashboard es un **panel con menú lateral**, no una pantalla única. Implementa los bocetos aprobados por el equipo el 01/11 (tarea 30, terminada el 04/11). Cada rol ve solo las pantallas y sedes que le corresponden.

```text
┌──────────────────────┬──────────────────────────────────────────────┐
│ INDUPLAC IoT         │ Resumen · Sede: Todas · 14/11  🕑  🔔 2       │
│                      ├──────────────────────────────────────────────┤
│ MONITOREO            │                                              │
│  • Resumen           │  ⚡ Energía     💧 Agua     ☀ UV     🏭 Prod. │
│  • Planta            │  [al día]      [al día]   [antiguo] [al día] │
│  • Oficinas          │                                              │
│  • Alertas (2)       │  Gráfico de consumo · alertas activas        │
│  • Histórico         │                                              │
│ GESTIÓN              │                                              │
│  • Umbrales          │                                              │
│  • Usuarios          │                                              │
│  • Auditoría         │                                              │
│ SISTEMA              │                                              │
│  • Estado de sedes   │                                              │
│ ──────────────────── │                                              │
│ Planta: al día       │                                              │
│ Oficinas: al día     │                                              │
│ Abraham · admin      │                                              │
└──────────────────────┴──────────────────────────────────────────────┘
```

| Pantalla | Qué muestra |
|---|---|
| **Resumen, Planta y Oficinas** | Tarjetas KPI (energía, agua, UV, producción, HH) con su estado: *al día*, *dato antiguo* o *sin datos*; gráfico y alertas activas |
| **Alertas** | Alertas activas e historial; jefes y admins las reconocen con un comentario |
| **Histórico** | Compara día con día y hora con hora; no compara si un período no tiene datos |
| **Umbrales** | Editar los umbrales de su sede y **simular** cuántas alertas habría dado el valor nuevo con los datos reales |
| **Usuarios y permisos** | Crear cuentas con clave temporal, desactivarlas y reenviar la invitación; los permisos salen del rol |
| **Auditoría** | Quién hizo qué, cuándo y desde dónde (nube o Edge, con o sin internet), en frases simples |
| **Estado de las sedes** | ¿Está llegando todo bien? Último dato, datos de las últimas 24 h, sensores, pendientes por subir, hora del equipo y si RDS está encendido |

- El mismo panel corre **en la nube** (S3) y **en el Edge** de planta, para seguir viendo los datos sin internet.
- En celular, el menú se abre con ☰.
- **App para celular (PWA, 05/12, tarea 58):** el dashboard en la nube se **instala como app** (Android: Chrome → ⋮ → *Instalar aplicación*; iPhone: Safari → Compartir → *Agregar a pantalla de inicio* con *Abrir como app web* activado). Abre a pantalla completa con su ícono y carga aunque la señal falle; los datos y el login siempre se piden en vivo. **En el celular (11/12, tarea 59):** barra de pestañas abajo (inicio del rol, Alertas con el número de activas, Histórico o Estado, y *Más* con el menú completo), un **resumen rápido por sede** arriba (alertas y si llegan los datos; un toque lleva a la sede) y tarjetas en 2 columnas. En el computador se ve igual que antes. **Si se borra la nube (12/12, tarea 65):** respaldo diario de las tablas y los usuarios a **us-west-2** (Lambda `induplac-respaldo`) y script para restaurar y medir cuánto tarda ([`backend/README.md`](backend/README.md) §9). **Si se rompe el Edge o se borra la nube (12/12, tarea 66):** un Edge nuevo **se restaura solo** desde la nube al arrancar (4 semanas + contadores), y el Edge puede **reenviar su historia** a una nube restaurada ([`edge/README.md`](edge/README.md), recuperación). **La nube con un comando (12/12, tarea 68):** el Learner Lab de Felipe se desactivó por presupuesto y se perdió la nube; ahora se recrea entera con CloudFormation ([`infra/README.md`](infra/README.md)). Defensa completa en [`docs/continuidad.md`](docs/continuidad.md). **Sesión recordada (12/12, tarea 67):** casilla "Mantener la sesión iniciada" en el login: la app renueva sola el token de Cognito y queda abierta hasta 30 días (7 para admins). "Salir" cierra solo ese dispositivo. **Link para instalar (11/12, tarea 62):** [induplac-dashboard-385069870090.s3.us-east-1.amazonaws.com/index.html#instalar](https://induplac-dashboard-385069870090.s3.us-east-1.amazonaws.com/index.html#instalar) (o el QR en [`docs/app/qr-instalar.png`](docs/app/qr-instalar.png)). En Android instala con un botón; en iPhone muestra los pasos. La app instalada **se actualiza sola** al publicar una versión nueva (tarea 63). **Avisos al celular (12/12, tareas 60 y 61):** en Más → 🔔 *Activar avisos*, llega una notificación cuando hay una **alerta nueva** o una **sede se queda sin conexión** (y cuando vuelve), solo de tus sedes. Puesta en marcha en [`backend/README.md`](backend/README.md) §8.

---

# 🏢 10. Roles, sedes y permisos

Los permisos salen del **grupo de Cognito** (qué puede hacer) y del atributo **`custom:sede`** (dónde): `planta`, `oficinas` o `todas`. El usuario no puede cambiarse de sede.

| Rol (grupo) | Sedes | Ver actual | Histórico | Reconocer alertas | Umbrales, usuarios y auditoría | MFA |
|---|---|:---:|:---:|:---:|:---:|:---:|
| **Admin general** (`admin-general`) | Todas | ✅ | ✅ | ✅ | ✅ todas las sedes | Obligatorio |
| **Admin de sede** (`admin-sede`) | La suya | ✅ | ✅ | ✅ | ✅ solo su sede | Obligatorio |
| **Jefe** (`jefe`) | La suya | ✅ | ✅ | ✅ | ❌ | Obligatorio |
| **Operario** (`operario`) | La suya | ✅ | ❌ | ❌ | ❌ | Opcional |

- **Login obligatorio** siempre, con o sin internet (ADR-09). Las cuentas nuevas tienen una **clave temporal** que se cambia en el primer ingreso.
- **MFA (TOTP, Microsoft Authenticator):** Cognito queda en modo *Opcional* y el dashboard obliga el registro a jefes y admins (tarea 31).
- Los registros de **auditoría y alertas no se pueden borrar**.

---

# 📅 11. Comparación histórica

La plataforma contará con un selector de período:

```text
┌─────────────────────────────┐
│ PERÍODO                     │
│                             │
│ [ Día ▼ ]                   │
└─────────────────────────────┘
```

Opciones:

- Día.
- Semana.
- Mes.

El período de comparación se adaptará a la selección.

### Ejemplo: Día

```text
Hoy
vs.
Día anterior
```

### Ejemplo: Semana

```text
Esta semana
vs.
Semana anterior
```

### Ejemplo: Mes

```text
Este mes
vs.
Mes anterior
```

También se podrá utilizar un promedio histórico cuando corresponda.

---

# 📈 12. Tabla comparativa

Una de las funciones principales será una tabla que permita analizar ambos locales.

| Local | Período actual | Período anterior | Variación | Estado |
|---|---:|---:|---:|---|
| Local 1 | 50 kW | 42 kW | +19 % | ⚠️ |
| Local 2 | 48 kW | 47 kW | +2 % | 🟢 |

La misma estructura podrá utilizarse para:

- Electricidad.
- Agua.
- Producción.
- HH.
- Otros indicadores disponibles.

El usuario podrá cambiar entre día, semana y mes sin necesitar una pantalla independiente para cada análisis.

---

# 📡 13. Calidad y antigüedad de los datos

El dashboard también indicará qué tan reciente es cada dato.

### Dato actualizado

```text
⚡ 50 kW

🟢 Actualizado
Última lectura: hace 15 segundos
```

### Dato antiguo

```text
⚡ 50 kW

🟠 Último dato conocido
Última lectura: hace 37 minutos
```

### Sin información

```text
⚡ --

🔴 SIN DATOS
Última lectura: hace 3 horas
```

Esto evita interpretar un dato antiguo como si fuera una medición actual.

---

# 🧪 14. Simulación IoT con Wokwi y Flujo de Comunicación

La **demo es 100 % en Wokwi** (sin hardware físico). Cada ESP32 simulado emula los sensores de su local, se conecta a internet por la red virtual de Wokwi (`WiFi.begin("Wokwi-GUEST", "")`) y publica su telemetría en el broker MQTT de la simulación.

### Broker MQTT de la simulación

| Dato | Valor |
| :--- | :--- |
| Servicio | **EMQX Serverless** (plan gratuito, *spend limit* 0) |
| Puerto | **8883** (MQTT sobre TLS); 8084 (WebSocket TLS) para pruebas |
| Usuarios | Uno por dispositivo: `esp32-local1`, `esp32-local2`, `edge-local1`, `edge-local2` |
| Topics | `induplac/local1/telemetria` · `induplac/local2/telemetria` (QoS 1) |

> En el diseño real el broker vive **dentro de la planta** (Mosquitto en la Raspberry Pi). En la simulación va en la nube porque Wokwi corre en el navegador y no alcanza una red local. Detalle completo en [`docs/broker-mqtt.md`](docs/broker-mqtt.md).

### Mapeo de Sensores en Wokwi
- **Electricidad (kW):** potenciómetro analógico que simula un transformador de corriente (sensor CT SCT-013).
- **Consumo de agua (m³):** generador de pulsos que simula un caudalímetro de turbina tipo YF-S201.
- **Radiación solar (UV):** sensor analógico que simula un fotodiodo UV con escala UVI 0–12.
- **Oficinas (Local 2):** sin UV ni producción. La energía se mide con dos potenciómetros, **climatización** e **iluminación**, y el total es la suma. Prototipo en [`simulation/wokwi-local2/`](simulation/wokwi-local2/README.md).

### Formato de Telemetría (Payload JSON MQTT)

Un mensaje por local cada 5 segundos. Ejemplo del Local 1:

```json
{
  "device_id": "esp32-local-01",
  "seq": 10452,
  "ts": 1759874400,
  "energia_kw": 42.7,
  "agua_m3_acum": 1532.418,
  "agua_m3h": 3.2,
  "uv_index": 5.4,
  "produccion_acum": 312,
  "personal_activo": 18
}
```

- `device_id + seq` identifica cada lectura: el Edge descarta reenvíos duplicados.
- `ts` en hora UTC, sincronizada por NTP.
- El Local 2 no envía UV ni producción, y separa la energía en climatización e iluminación.

---

# 📴 15. Arquitectura Híbrida y Sincronización Cloud (Edge ↔ AWS ↔ Dashboard)

> Regla general: **el Edge filtra, guarda, agrega y alerta; AWS consolida, compara y decide.** Registro formal en [`docs/decisiones-tecnicas.md`](docs/decisiones-tecnicas.md) (ADR-01 a ADR-10).

```mermaid
flowchart TD
    subgraph WOKWI["Simulación Wokwi (navegador)"]
        ESP1["ESP32 Local 1<br/>(planta)"]
        ESP2["ESP32 Local 2<br/>(oficinas)"]
    end

    subgraph BROKER["Broker MQTT — EMQX Serverless (TLS 8883)"]
        T1["induplac/local1/telemetria"]
        T2["induplac/local2/telemetria"]
    end

    subgraph EDGE["Edge Gateway (Raspberry Pi)"]
        MQ["Cliente MQTT"]
        CRUDO[("SQLite<br/>lecturas crudas (30 días)")]
        AGR["Agregador 15 min<br/>+ alertas locales"]
        INT[("SQLite<br/>intervalos (is_synced)")]
        DLOC["Dashboard de planta<br/>+ API local"]
    end

    subgraph AWS["AWS (Learner Lab, us-east-1)"]
        APIGW["API Gateway"]
        LAMBDA["Lambda induplac-api<br/>ingesta + alertas + consulta"]
        DDB[("DynamoDB<br/>intervalos y alertas")]
        LCFG["Lambda induplac-config<br/>(en la VPC)"]
        RDS[("RDS PostgreSQL<br/>permisos, umbrales, catálogo")]
        COG["Cognito<br/>cuentas + MFA"]
        S3["S3<br/>dashboard de gerencia"]
    end

    ESP1 -->|MQTTS| T1
    ESP2 -->|MQTTS| T2
    T1 --> MQ
    T2 --> MQ
    MQ --> CRUDO --> AGR --> INT
    INT --> DLOC
    INT -->|"HTTPS · POST /intervalos (lotes de 50)"| APIGW
    APIGW --> LAMBDA --> DDB
    APIGW -->|"GET /config/..."| LCFG --> RDS
    S3 -.->|"el navegador carga el dashboard"| USR["Gerencia"]
    USR -->|"HTTPS · GET /api/..."| APIGW
```

### Qué sube a la nube

Solo **intervalos de 15 minutos agregados y validados**, nunca la lectura cruda (ADR-05): promedio de electricidad y agua, máximo de UV, producción y HH. Cada intervalo se identifica por `local + inicio_intervalo` y se guarda con *upsert*: reenviarlo no lo duplica.

### Estados Operacionales del Sistema

1. **🟢 Online:** el Edge guarda, agrega y sube los intervalos casi de inmediato (pendientes ≈ 0). La planta lee el Edge; gerencia lee AWS.
2. **🔴 Offline (cae el enlace a AWS):** el ESP32, el broker local, el Edge y el **dashboard de planta siguen funcionando igual**, con datos en tiempo real y alertas locales. Solo cambia el indicador a `🔴 OFFLINE`. Los intervalos se acumulan en SQLite con `is_synced = 0`. Gerencia ve el local como desconectado, con su último dato.
3. **🟡 Sincronizando:** al volver la conexión, el Edge sube los pendientes en lotes de 50, en orden cronológico, y las alertas generadas offline se actualizan en la nube **sin duplicarse**. Con 0 pendientes vuelve a `🟢 ONLINE`.

> **Conectividad:** en el diseño, el Edge llega a AWS por una **VPN Site-to-Site IPsec** hacia una API Gateway privada. En el MVP la VPN queda documentada y no se demuestra (2026-10-14): la demo usa HTTPS contra una API Gateway pública. Detalle en [`docs/modo-offline.md`](docs/modo-offline.md) e [`infrastructure/README.md`](infrastructure/README.md).

### Contrato entre el dashboard y la API

El dashboard usa la misma API en planta (Edge) y en la nube (AWS), definida en [`docs/api-dashboard.md`](docs/api-dashboard.md). Por eso **el mismo build** funciona en los dos lugares.

---

# 🔐 16. Ciberseguridad (Estrategia de Defensa en 5 Capas)

La seguridad no se aborda como un complemento tardío, sino como una propiedad estructural del diseño híbrido:

```mermaid
flowchart LR
    subgraph C1["1. Sensores & MQTT"]
        ESP[ESP32] -->|MQTTS + TLS 8883<br/>Credenciales por dispositivo| Broker
    end

    subgraph C2["2. Edge Gateway"]
        Broker -->|SQLite con Checksum<br/>Roles IAM de menor privilegio| Edge[Raspberry Pi]
    end

    subgraph C3["3. Enlace Híbrido"]
        Edge -->|HTTPS / TLS<br/>Idempotencia por intervalo| AWS[AWS Cloud]
    end

    subgraph C4["4. Gestión de Acceso"]
        AWS -->|Login + MFA<br/>Permisos por usuario| Dash[Dashboard React]
    end
```

### Las 5 Capas de Protección

1. **Capa 1 — Dispositivos y Protocolo MQTT:**
   - **MQTTS con TLS (Puerto 8883):** Canal cifrado en la red local.
   - **Autenticación por dispositivo:** Credenciales individuales para cada ESP32; se rechazan conexiones anónimas.
   - **Validación de límites físicos:** El Gateway descarta lecturas incoherentes (ej. $kW < 0$ o $kW > 500$) para neutralizar inyecciones de datos.

2. **Capa 2 — Gateway Edge (Raspberry Pi & SQLite):**
   - **Zero Hardcoding:** Credenciales de AWS y broker almacenadas exclusivamente en `.env` (excluido de Git mediante `.gitignore`).
   - **Mínimo privilegio:** en el diseño, credenciales IAM acotadas a la ingesta. En el MVP (el Learner Lab no permite crear usuarios IAM) la ingesta se protege con una clave compartida en la cabecera `x-induplac-key`.
   - **Integridad local:** Hashes de control para detectar adulteración manual de la base de datos SQLite mientras opera offline.

3. **Capa 3 — Sincronización y Enlace Cloud:**
   - **Idempotencia:** cada intervalo se identifica por `local + inicio_intervalo` y cada alerta por `local + variable + inicio_intervalo`; reenviar no duplica.
   - **Canal seguro:** Transporte exclusivo mediante HTTPS / TLS 1.3.

4. **Capa 4 — Control de Acceso en Dashboard:**
   - **Login obligatorio** para ver el dashboard, con o sin internet (ADR-09).
   - **Clave temporal** creada por el Administrador y **cambio obligatorio** en el primer ingreso; nadie puede ver la clave personal.
   - **Permisos por rol y sede:** 4 grupos de Cognito y el atributo `custom:sede` (sección 10).
   - **MFA (Microsoft Authenticator)** obligatorio para jefes y admins, opcional para operarios.

Los roles y permisos vigentes están en la **sección 10** (4 grupos de Cognito + sede).

5. **Capa 5 — Privacidad y Cumplimiento Normativo (Ley 19.628 - Chile):**
   - Las métricas de Horas Hombre (HH) son estrictamente agregadas y anónimas (ej. `trabajadores_activos: 12`, `hh_turno: 96`).
   - No se almacenan nombres, RUTs ni datos personales de los colaboradores de Induplac.

**Seguridad en el desarrollo (DevSecOps):** cada Pull Request pasa por detección de secretos (`gitleaks`), revisión de dependencias (`npm audit`, `pip-audit`), análisis estático (Bandit, Semgrep) y un escaneo pasivo con **OWASP ZAP** del dashboard. Si un control encuentra algo grave, el PR no puede entrar a `main` ([`docs/devops.md`](docs/devops.md)).

> 📖 Consulta la documentación técnica completa en [**`docs/ciberseguridad.md`**](docs/ciberseguridad.md).

---

# 🗂️ 17. Estructura del repositorio

```text
Induplac/
│
├── README.md
├── AGENTS.md · CLAUDE.md · GEMINI.md   ← reglas para asistentes de IA
├── CONTRIBUTING.md
├── .github/workflows/  ← CI (pruebas + seguridad) y despliegue
├── .zap/rules.tsv      ← qué alertas de OWASP ZAP bloquean un PR
├── ansible/            ← configuración del Edge de cada sede (Ansible)
│
├── docs/
│   ├── CONTEXTO.md            ← fuente de verdad de las decisiones
│   ├── EN-CURSO.md            ← tablero: quién hace qué
│   ├── notas-de-avance.md     ← bitácora de sesiones
│   ├── GUIA-EQUIPO.md         ← el proyecto explicado en simple
│   ├── pauta-entrega.md       ← pauta de la entrega del 21/10
│   ├── pauta-mvp.md           ← pauta de la entrega del 25/11 (la reutiliza el examen)
│   ├── mvp/                   ← API REST, backend, calidad, PRINCE2, backlog, evidencias
│   ├── roles-raci-gantt.md    ← roles, RACI y Carta Gantt (+ Excel en planificacion/)
│   ├── scrum-pmi.md · cloud-tecnologias.md · conclusiones.md
│   ├── api-dashboard.md       ← contrato entre el dashboard y la API
│   ├── broker-mqtt.md         ← broker de la simulación
│   ├── decisiones-tecnicas.md ← ADR-01 a ADR-10
│   ├── devops.md              ← pipeline: CI, DevSecOps, quality gate y despliegue
│   ├── modo-offline.md
│   ├── ciberseguridad.md
│   ├── continuidad.md         ← qué pasa si se cae la nube o el Edge (respaldo y recuperación)
│   └── arquitectura.md
│
├── dashboard/        ← React + TypeScript + Vite + Tailwind
├── backend/          ← Lambdas (API, configuración, avisos y respaldo), simulador del Edge y scripts
├── infra/            ← CloudFormation: toda la nube con un comando (desplegar.sh)
├── ansible/          ← configura los Edge de cada sede
├── edge/             ← agente Edge en Python (SQLite, 15 min, alertas, sync)
├── simulation/       ← ESP32 en Wokwi (wokwi-local1/)
├── sensors/
└── infrastructure/   ← redes, VPC, VPN y costos
```

---

# 🧩 18. Tecnologías

| Área | Tecnología | Estado |
|---|---|---|
| **Microcontrolador** | ESP32 (sensores analógicos y digitales) | ✅ Funcionando (Wokwi) |
| **Simulación** | Wokwi (Wi-Fi virtual `Wokwi-GUEST`) | ✅ Funcionando |
| **Broker MQTT** | EMQX Serverless (MQTTS 8883) · diseño real: Mosquitto en la Raspberry Pi | ✅ Funcionando |
| **Edge Gateway** | Raspberry Pi + Python + SQLite (`is_synced`) | ✅ Funcionando: un Edge por sede en 2 EC2 del lab (servicio `induplac-edge`, desde el 18/11) |
| **API** | Amazon API Gateway (HTTP API) | ✅ Funcionando |
| **Cómputo cloud** | AWS Lambda (Python 3.12): `induplac-api` y `induplac-config` | ✅ Funcionando |
| **Base de datos cloud** | Amazon DynamoDB on-demand (intervalos y alertas) | ✅ Funcionando |
| **Base de datos relacional** | Amazon RDS PostgreSQL (permisos, umbrales, catálogo), solo accesible desde la Lambda | ✅ Funcionando (se enciende para configurar y para la demo) |
| **Autenticación** | Amazon Cognito: 4 grupos (`admin-general`, `admin-sede`, `jefe`, `operario`) + `custom:sede`, MFA TOTP según el rol | ✅ Conectado al dashboard y a la API |
| **Dashboard** | React + TypeScript (Vite, Tailwind CSS, Chart.js) | ✅ Funcionando |
| **Hosting del dashboard** | Amazon S3 (HTTPS) | ✅ Funcionando |
| **Conectividad cloud** | VPN Site-to-Site IPsec + API Gateway privada | Diseño, no se demuestra |
| **Redes en planta** | VLANs segmentadas, *Zero Inbound Ports* | Diseño |
| **Hora sin internet** | RTC DS3231 + la Pi como servidor NTP (ADR-10) | Diseño |
| **Control de versiones** | Git + GitHub (ramas, Pull Requests, `main` protegida con el ruleset `proteger-main` y versiones `v0.1` a `v0.7`) | En uso |
| **CI/CD** | GitHub Actions: build, lint, pruebas y despliegue a S3 y Lambda con verificación `/health` | ✅ En uso |
| **DevSecOps** | `gitleaks`, `npm audit`, `pip-audit`, Bandit, Semgrep y OWASP ZAP (baseline) en cada PR | ✅ En uso (desde el 13/11) |
| **Configuración de equipos** | Ansible: playbook baseline del Edge, idempotente, con vuelta a una versión anterior ([`ansible/`](ansible/README.md)) | ✅ Probado en 2 EC2 (17/11) y dejando el Edge corriendo en cada una (18/11) |
| **Documentación** | Markdown + Mermaid | En uso |

---

# 🏃 19. Plan de desarrollo

Scrum con tres sprints de una semana (detalle en [`docs/scrum-pmi.md`](docs/scrum-pmi.md)) y, para la implementación real en Induplac, las 5 fases PMI de la Carta Gantt ([`docs/roles-raci-gantt.md`](docs/roles-raci-gantt.md)).

| Sprint | Objetivo | Resultado |
|---|---|---|
| **Sprint 1** (05–09/10) | Diseño y documentación | Arquitectura híbrida, decisiones (ADR) y estructura del repositorio ✅ |
| **Sprint 2** (12–16/10) | Captura y visualización | Broker EMQX, backend en AWS y dashboard con datos simulados ✅ |
| **Sprint 3** (19–23/10) | Integración híbrida y demo | Wokwi, Edge con modo offline, RDS, Cognito y **demo del 21/10** ✅ |

**Después del Sprint 3:** roles por sede en Cognito (tarea 26), endpoints de gestión (reconocer alertas, usuarios y simulación de umbrales, tarea 28), auditoría local del Edge (tarea 29), dashboard rediseñado con 7 pantallas (tarea 30) y DevSecOps en el CI (tarea 32). Después: la **entrega del 25/11** ([`docs/pauta-mvp.md`](docs/pauta-mvp.md)).

**Cómo se trabaja:** cada tarea se reserva en [`docs/EN-CURSO.md`](docs/EN-CURSO.md), se hace en su rama y entra a `main` por Pull Request con la plantilla, revisión y CI en verde ([`docs/devops.md`](docs/devops.md)).

---

# 🧪 20. Pruebas de demostración

Se hacen en vivo con las perillas y botones del ESP32 en Wokwi (`simulation/wokwi-local1/`) y el Edge corriendo:

| # | Prueba | Cómo se provoca | Resultado esperado |
|---|---|---|---|
| 1 | **Datos normales** | Perillas bajas (energía ~15 %, agua ~2 %, UV bajo) | 🟢 ONLINE, valores en verde en el dashboard |
| 2 | **Alerta eléctrica** | Subir la perilla de energía (> 55 kW, o +20 % sobre el promedio de 4 semanas) | 🚨 Alerta de energía |
| 3 | **UV elevado** | Subir la perilla de UV (≥ 8) | 🚨 Alerta UV (riesgo para personal en exteriores) |
| 4 | **Posible fuga** | Caudal > 0,3 m³/h entre 22:00 y 06:00 o en fin de semana | 🚨 Alerta de fuga |
| 5 | **Pérdida de internet** | Cortar el enlace Edge → AWS | 🔴 OFFLINE: el Edge sigue guardando en SQLite y genera las alertas en local |
| 6 | **Recuperación** | Volver a conectar | 🟡 SINCRONIZANDO → 🟢 ONLINE, sin perder ni duplicar datos ni alertas |
| 7 | **Producción y HH** | Botón azul (+1 tablero) y botón verde (inicio/fin de turno) | Contadores al día, sin datos personales (Ley 19.628) |
| 8 | **Login seguro** | Usuario nuevo con clave temporal | Cambio obligatorio de clave y MFA con Microsoft Authenticator |

Las reglas de las pruebas 2, 3 y 4 también se prueban solas en cada Pull Request (`edge/tests/`).

**Pruebas automáticas:** **112** pruebas unitarias y de integración (61 del Edge, 46 de la API y 5 de la configuración) corren en cada PR, atadas a 17 requisitos. Al 17/11: **112/112 OK**. El detalle, con las listas de inspección manual, está en el [**plan de pruebas e inspección**](docs/mvp/plan-de-pruebas.md).

---

# 📌 21. Alcance del MVP

## Incluido

- [x] Dos locales con datos ficticios.
- [x] Electricidad, agua, producción, HH y UV.
- [x] Reglas de alerta definidas (energía, agua, UV).
- [x] Dashboard con vistas por sede, resumen general, alertas e históricos.
- [x] Login obligatorio, clave temporal, permisos por usuario y MFA (login simulado).
- [x] Panel de demostración del corte de red (simulado en el dashboard).
- [x] Broker MQTT con TLS y un usuario por dispositivo.
- [x] Backend en AWS: API Gateway + Lambda + DynamoDB.
- [x] Dashboard de gerencia publicado en S3.
- [x] ESP32 en Wokwi publicando al broker.
- [x] Edge en Python (SQLite, intervalos de 15 min, alertas locales, sincronización).
- [x] RDS PostgreSQL con la configuración, leída por la Lambda `induplac-config`.
- [x] Cognito con MFA probado en el Learner Lab.
- [ ] Login del dashboard con Cognito (hoy usa su login propio con las mismas reglas).
- [x] Ciberseguridad diseñada en 5 capas (implementación parcial).

## Fuera del alcance actual

- Instalación eléctrica e hidráulica real.
- Acceso a sistemas o datos reales de Induplac.
- Información personal real.
- VPN, VLANs y RTC funcionando (quedan documentados como diseño).
- Implementación industrial definitiva.

---

# 🗺️ 22. Roadmap

```text
[✓] Definición del problema, solución y variables
[✓] Arquitectura híbrida y decisiones (ADR-01 a ADR-10)
[✓] Contrato de datos del dashboard
[✓] Dashboard (vistas, alertas, históricos, login, permisos, demo)
[✓] Broker MQTT (EMQX Serverless)
[✓] Backend AWS (API Gateway + Lambda + DynamoDB)
[✓] Dashboard de gerencia en S3

[✓] ESP32 en Wokwi                       (tarea 3)
[✓] Edge en Python                       (tarea 4)
[✓] RDS + Lambda de configuración
[✓] Cognito con MFA (probado)            (tarea 6)
[✓] Wokwi → Edge → AWS de punta a punta
[✓] Demostración del prototipo          (21/10)
[✓] Cognito en el dashboard (21/10)
[✓] Umbrales desde RDS en induplac-api   (tarea 21, 04/11)
[✓] Roles por sede y endpoints de gestión (tareas 26 y 28)
[✓] Auditoría (nube y Edge offline)      (tarea 29)
[✓] Dashboard con 7 pantallas            (tarea 30, 04/11)
[✓] DevSecOps en el CI + main protegida  (tarea 32, 13/11)
[✓] MFA por rol                          (tarea 31, 17/11)
[✓] Token de Cognito en toda la API      (tarea 20, 17/11)
[✓] Ansible para configurar el Edge      (tarea 33, 17/11)
[✓] Versiones con nombre v0.1 a v0.7     (tarea 47)
[ ] Edge descarga los umbrales de la nube (tarea 44)
[✓] Entrega del MVP                     (25/11)
[ ] App para celular (PWA sobre AWS)
```

---

# 🔮 23. Trabajo futuro

Una futura implementación podría incorporar:

- Sensores reales autorizados por la empresa.
- Automatización de indicadores de producción.
- Automatización de HH.
- Alertas mediante correo o mensajería.
- Umbrales configurables.
- Mayor cantidad de locales.
- Integración con sistemas existentes.
- Mejoras de seguridad.
- Analítica avanzada.
- Predicción de consumo.

---

# 🤝 24. Contribución

`main` está **protegida** (ruleset `proteger-main`): nada entra sin Pull Request y los 6 checks del CI en verde.

```text
reservar en EN-CURSO ──► rama feature/ fix/ docs/ ──► commits ──► Pull Request
   (1er commit de la rama)                                   │
                                     CI: pruebas + seguridad ✅ + revisión
                                                             │
                                                    merge a main ──► bitácora
```

1. Revisa [`docs/EN-CURSO.md`](docs/EN-CURSO.md). Si la tarea está libre, resérvala como **primer commit de tu rama** y abre el PR de inmediato (puede ser *draft*).
2. Trabaja en tu rama con commits `feat:`, `fix:`, `docs:`, `refactor:` o `test:`.
3. Completa la plantilla del PR y agrega una entrada en [`docs/notas-de-avance.md`](docs/notas-de-avance.md).
4. Nunca subas credenciales ni `.env`. Avisa en el grupo con el link al PR.

Detalle en [`CONTRIBUTING.md`](CONTRIBUTING.md). Las IA siguen [`AGENTS.md`](AGENTS.md).

---

# ✅ 25. Estado actual: proyecto terminado

> 🎓 **Examen final presentado el 16/12/2026 · nota 7,0** · MVP entregado el 25/11 · Última actualización: 2026-12-18

**Funcionando:**
- Cadena completa: `Wokwi (ESP32) → EMQX → Edge (SQLite, 15 min, alertas offline) → API Gateway → Lambda → DynamoDB → dashboard en S3`.
- **Dashboard con 7 pantallas** por rol y sede: resumen, alertas con reconocimiento, histórico, umbrales con simulación, usuarios, auditoría y estado de las sedes.
- **Cognito** con 4 grupos y sede, login con clave temporal y MFA por rol; la API exige iniciar sesión en todas sus rutas.
- **Umbrales:** se editan en RDS y se copian a DynamoDB, que es lo que usa la API para las alertas.
- **Auditoría** en la nube y en el Edge (también sin internet, se sube al reconectar).
- **CI/CD con DevSecOps:** pruebas, secretos, dependencias, SAST y OWASP ZAP en cada PR; `main` protegida.
- **Ansible:** el Edge de cada sede se configura con un playbook idempotente, en la versión que se elija (`v0.1` a `v0.7`).
- **App para el celular (PWA):** se instala desde un link o QR, se actualiza sola, recuerda la sesión (30 días, 7 para admins) y manda **avisos** de alertas nuevas y de sedes sin conexión (tareas 58 a 64 y 67).
- **Continuidad:** respaldo diario a us-west-2, el Edge se restaura solo desde la nube y le reenvía su historia, y **toda la nube se crea con un comando** (CloudFormation), también en otra región. Cada Edge tiene su respaldo diario y hay un kit para recuperar sin GitHub. Ver [`docs/continuidad.md`](docs/continuidad.md) (tareas 65, 66, 68 y 69).

**✅ Nube recuperada (15/12):** el 12/12 se desactivó el Learner Lab de Felipe y se perdió la nube. Se reconstruyó **en otra cuenta real de AWS** (la de Abraham) con [`infra/desplegar.sh`](infra/README.md). El link cambió: [dashboard](https://induplac-dashboard-385069870090.s3.us-east-1.amazonaws.com/index.html) (**sin servicio desde el 18/12**: AWS quedó apagado al terminar el ramo). La historia original se perdió: la actual se cargó con el simulador.

**✅ Recuperación probada (15/12, tarea 69):** de cuenta vacía a dashboard con datos en 30 a 35 min; nube completa en us-west-2 en 2 min 38 s; un Edge recupera su historia en 4 s. Tiempos y límites en [`docs/continuidad.md`](docs/continuidad.md).

**⏳ Recuperación sin GitHub (tarea 70):** el kit reconstruye todo con un comando, sin GitHub, npm ni PyPI. Probado con AWS simulado; falta en AWS real.

**Cierre (18/12):** el prototipo se presentó en el examen final con una presentación de 15 minutos, documentación técnica y demo en vivo, y obtuvo **nota 7,0**. AWS quedó apagado. Para volver a levantarlo: [`infra/README.md`](infra/README.md) (`infra/desplegar.sh`).

**Mejoras futuras (no se harán en el ramo):**
- Umbrales en el Edge: hoy el Edge usa límites fijos; si se cambian en el dashboard, solo cambian en la nube (tarea 44).
- Capturas que faltan en las evidencias (tarea 43).
- Probar el kit de recuperación sin GitHub en un AWS real (tarea 70).
- Fijar el reloj en la prueba de MFA, que a veces falla si el código cambia justo a la mitad.
- Límites que reconocemos: sensores simulados, VPN solo diseñada, respaldo automático en la misma cuenta, dos listas de usuarios (nube y planta) y cambio de región manual.

El estado de cada tarea está en [`docs/EN-CURSO.md`](docs/EN-CURSO.md) y el detalle de cada sesión en [`docs/notas-de-avance.md`](docs/notas-de-avance.md). Los datos son ficticios.

---

<div align="center">

## 🏭 Induplac IoT

**Problemáticas Globales y Prototipado · Duoc UC**

*Del dato al análisis. Del análisis a la decisión.*

</div>
