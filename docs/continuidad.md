# Continuidad: ¿qué pasa si Induplac "no está"?

> Para la defensa del examen (16/12/2026). Responde la pregunta del profe: **¿qué pasa si se cae o se borra la nube, o si se rompe el Edge?**
> Tareas 60/61 (avisos), 65 (respaldo a us-west-2), 66 (el Edge se restaura y reenvía), 68 (la nube se recrea con un comando) y 69 (pruebas reales, otra región, respaldo de los Edge y kit). Simulacro del 15/12: Felipe y Abraham, en una cuenta real de AWS con datos simulados.

## La idea en una frase

**La nube y el Edge se respaldan mutuamente.** Si se borra AWS, la planta no se detiene y el Edge le devuelve los datos a la nube. Si se rompe el Edge, la nube tiene la copia, avisa al celular, y un Edge de repuesto se restaura solo.

## Los escenarios

| Escenario | ¿La planta sigue? | ¿Qué se pierde? | ¿Cómo vuelve? | ¿Cuánto tarda? |
|---|---|---|---|---|
| **Se corta internet** en una sede | ✅ Sí: sensores, alertas y dashboard de planta en el Edge | Nada: el Edge guarda todo como pendiente | Solo, al volver internet (sube en lotes de 50) | Automático |
| **Se cae AWS** (servicio caído) | ✅ Sí, igual que arriba | Nada | Solo, cuando AWS vuelve | Automático |
| **Se borra una región** de AWS | ✅ Sí | Casi nada: datos en el respaldo diario (us-west-2) y la historia de cada Edge | `infra/otra_region.sh`: crea la nube completa en us-west-2, carga el respaldo y cambia los Edge | **2 min 38 s** la nube + **5 s** los Edge |
| **Se pierde la cuenta entera** (nos pasó el 12/12, ver abajo) | ✅ Sí, con Raspberry Pi físicas (en el prototipo no: los Edge eran EC2 de la misma cuenta) | Todo lo de la cuenta, incluido el respaldo en us-west-2. Quedan los Edge físicos y el kit | `infra/desplegar.sh` en otra cuenta, más el kit o `recuperar.py reenviar` | **30 a 35 min** hasta ver datos, sin contar los Edge |
| **Se rompe el Edge** de una sede | ❌ Esa sede no, hasta cambiarlo (la otra sí) | Lo que no cubre el buffer del ESP32 (~2 h en el diseño; 50 lecturas ≈ 4 min en Wokwi) | Se enchufa el repuesto (preparado con Ansible) y **se restaura solo** desde la nube | **4 s** en recuperar la historia (sin contar cambiar el equipo) |

**Cómo se entera alguien:** a los 30 min sin datos de una sede, llega al celular "📡 Sede sin conexión", y "✅ volvió" cuando se recupera (tarea 61).

## ¿Por qué no tener la nube duplicada en otra región?

Felipe propuso tenerla duplicada en otra región. AWS define 4 estrategias de recuperación ante desastres, de la más barata a la más cara:

| Estrategia | Qué es | Vuelve en | Costo |
|---|---|---|---|
| **Respaldo y restauración** ← la nuestra | Copias de los datos en otra región; si se borra, se reconstruye | Horas | Bajo |
| Pilot light | Datos replicados en vivo, servidores apagados | Decenas de minutos | Medio |
| Warm standby | Copia chica funcionando en otra región | Minutos | Alto |
| Multi-sitio activo-activo | Todo duplicado y funcionando en 2 regiones | Casi cero | El más alto |

La guía de AWS (Well-Architected) dice que **no hay que elegir una estrategia más exigente de lo que el negocio necesita**, por el costo de la infraestructura duplicada. En Induplac, **el Edge ya mantiene la operación de la planta** aunque la nube no esté, así que la nube no necesita volver en minutos. Por eso basta con la estrategia más barata, y la idea de Felipe se aplicó en versión económica: la otra región se levanta **cuando hace falta**, desde el respaldo y la infraestructura como código. **Mejora futura:** cambio automático de región, si Induplac necesita volver más rápido.

Fuentes: [AWS Well-Architected REL13-BP02](https://docs.aws.amazon.com/wellarchitected/latest/framework/rel13-bp02.html) · [Disaster recovery options in the cloud](https://docs.aws.amazon.com/whitepapers/latest/disaster-recovery-workloads-on-aws/disaster-recovery-options-in-the-cloud.html).

## Caso real: se nos borró la nube (12/12/2026)

El sábado 12/12 a las 22:44 el Learner Lab de Felipe **se desactivó**: se acabó el presupuesto de US$50 (el contador marcaba $33,2, porque se actualiza cada 8 a 12 horas). Se perdió **todo lo que había en esa cuenta**: tablas, Lambdas, Cognito, el bucket del dashboard, los Edge en EC2 y también el respaldo en us-west-2, porque estaba en la misma cuenta.

**Qué no se perdió:** el código, la configuración y las guías (todo en el repo, con Ansible para los Edge) y el broker MQTT (EMQX, fuera de AWS).

**La historia original sí se perdió.** El respaldo diario estaba programado, pero todavía no aplicado en AWS, e iba en la misma cuenta. Los Edge del prototipo también eran EC2 de esa cuenta. Con Raspberry Pi físicas, cada sede habría conservado su historia. La historia actual se cargó con `simular_edge.py`.

**Cómo volvimos (14 y 15/12):** `infra/desplegar.sh` en el Learner Lab de Abraham, variables del repo y Deploy, primer usuario e historia simulada. Entre 30 y 35 minutos, incluida la corrección de un error. Los Edge se instalaron al día siguiente.

**Lo que aprendimos:**
- **Hay que probar la recuperación de verdad.** La plantilla pasaba la validación automática (`cfn-lint`) y falló en AWS real: Cognito ya no acepta `UnusedAccountValidityDays`. Se corrigió en el momento.
- **Otra región no basta si se pierde la cuenta.** Hace falta una copia fuera de ella: hoy, el kit; en producción, además, un respaldo automático en otra cuenta de AWS con S3 Object Lock.
- **La infraestructura tiene que estar como código.** Antes, recrear todo era una noche de clics.
- **Vigilar el gasto.** El contador del lab va atrasado: *End Lab* al terminar. En producción se pondría una alerta de presupuesto (AWS Budgets).

## Qué tenemos hecho (y dónde)

| Pieza | Para qué | Dónde |
|---|---|---|
| Edge con SQLite que **nunca borra** intervalos | La planta opera sin nube y guarda toda su historia | `edge/`, `docs/modo-offline.md` |
| **Avisos al celular** de sede sin conexión | Alguien se entera aunque nadie mire el dashboard | Tareas 60/61, `backend/README.md` §8 |
| **Respaldo diario a us-west-2** + PITR en todas las tablas | Si se borra la nube, los datos están en otra región | Tarea 65, `backend/README.md` §9 |
| `restaurar_respaldo.py` | Recrea tablas, datos y usuarios, y **mide el tiempo** | `backend/scripts/` |
| `recuperar.py reenviar` | El Edge le devuelve su historia a la nube restaurada | Tarea 66, `edge/README.md` |
| El Edge nuevo **se restaura solo** | Cambiar una Raspberry = enchufar el repuesto | Tarea 66, `edge/README.md` |
| **Respaldo diario de cada Edge** a us-west-2 | Recupera también los usuarios de planta, las lecturas de 5 s y la auditoría local | Tarea 69, `infra/respaldo_edges.sh` |
| **Nube completa en la otra región** | Si falla us-east-1, se levanta us-west-2 y los Edge se cambian | Tarea 69, `infra/otra_region.sh` |
| **Kit de recuperación** | Código, Lambdas, librerías, dashboard compilado y datos, fuera de AWS y GitHub, sin claves. `RECUPERAR.sh` reconstruye todo con un comando | Tareas 69 y 70, `infra/kit_recuperacion.sh` |
| Ansible | Deja un Edge nuevo igual a los demás con un comando | `ansible/` |
| **CloudFormation** (`infra/`) | Recrea toda la nube con un comando, en cualquier cuenta | Tarea 68, `infra/README.md` |

## Costos en una instalación real

- **Base local (SQLite):** gratis, de dominio público, viene con Python.
- **Edge por sede:** Raspberry Pi 5 de 4 GB (~$125.000 en Chile, dic. 2026) con SSD (las microSD se gastan con escrituras cada 5 s) y una UPS chica. **Repuesto:** una Raspberry más, preparada con Ansible.
- **Espacio:** un año de intervalos ≈ 21–35 MB y las lecturas crudas de 30 días ≈ 260 MB. Con 32 GB alcanzan años de historia y meses sin internet.
- **Respaldo en S3:** se guardan los últimos 30 días (regla de expiración del bucket). Pesa pocos MB por día.

## Resultados (15/12/2026, AWS real, datos simulados)

| Medición | Resultado |
|---|---|
| Crear la nube con un comando (sin RDS) | 1 min 53 s |
| Agregar RDS | 10 min 14 s |
| De cuenta vacía a dashboard con datos | 30 a 35 min |
| Respaldar la nube en us-west-2 | 5.580 registros en 6 s, sin errores |
| Restaurar solo los datos en us-west-2 (tablas de prueba) | 121 s, con las mismas cantidades |
| **Nube completa en us-west-2** | **2 min 38 s** (crear 98 s, datos y usuarios 24 s, dashboard 32 s, comprobar 4 s) |
| Cambiar los 2 Edge a us-west-2 | 5 s |
| Volver a us-east-1 y reenviar | 21 s (45 intervalos y 4 alertas) |
| Edge sin base: historia desde la nube | 4 s (2.736 intervalos y 1 alerta) |
| Edge sin base: desde su propio respaldo | 4 s (2.742 intervalos y 217 lecturas) |
| Reenviar 2 días de historia a la nube | 1 s (207 intervalos) |
| Avisos al celular | ✅ Alerta crítica, sede sin conexión y reconexión (una alerta tardó unos 3 min en llegar al teléfono) |

**Qué no incluyen:** los 2 min 38 s no cuentan la preparación (respaldo y copia del código) ni RDS. Los 4 s no cuentan cambiar una Raspberry.

**Para repetirlo** (CloudShell, desde la raíz del repo; detalle en [`infra/README.md`](../infra/README.md)): `infra/simulacro.sh`, `infra/respaldo_edges.sh simulacro` e `infra/otra_region.sh`.

## ¿Dependemos de GitHub? (tarea 70)

Para **funcionar**, no. Para **recuperarse**, tampoco, si se usa el kit:

| Paso | Con el repositorio | Con el kit |
|---|---|---|
| Código | GitHub | Va dentro |
| Lambdas | npm y PyPI | Ya empaquetadas |
| Dashboard | GitHub Actions o npm | Ya compilado: solo se le ponen los valores de la nube nueva |
| Datos y usuarios | `restaurar_respaldo.py` | Los carga `RECUPERAR.sh` |
| Edge nuevo | Ansible baja el repo y usa PyPI | `KIT=carpeta bash infra/instalar_edges.sh` |

Sigue necesitando AWS, el broker EMQX y, para un Edge nuevo, los paquetes de Ubuntu. En una empresa, el repositorio sería de Induplac y el kit, su plan B.

**Si us-east-1 cae de verdad:** `infra/otra_region.sh` usa el último respaldo y el código que ya están en us-west-2. Antes se detenía en el primer paso, porque le pedía un respaldo a la región caída.

**Estado:** probado con AWS simulado, bloqueando GitHub, npm y PyPI. ⏳ Falta probarlo en AWS real: el kit, en una cuenta sin la nube de Induplac, y la otra región, con `SIN_PRINCIPAL=si`.

## Lo que reconocemos (y cómo lo cubriríamos)

- **El respaldo está en la misma cuenta** (el Learner Lab no deja usar dos cuentas juntas). Si se pierde la cuenta, se pierde el respaldo, como pasó el 12/12. En producción: otra cuenta de AWS con S3 Object Lock. Mientras tanto, está el kit de recuperación, que hay que volver a generar cada cierto tiempo.
- **El primer usuario y los Edge se configuran aparte** (`infra/crear_usuario.sh` y Ansible). Las contraseñas no se pueden recrear: cada uno recibe una clave temporal por correo.
- **Si el Edge está caído más de lo que cubre el buffer del ESP32**, esas lecturas se pierden. Mitigación: repuesto en la sede, aviso al celular a los 30 min y SSD + UPS para que el Edge falle menos.
- **Las contraseñas de Cognito no se pueden respaldar** (AWS no las entrega): al restaurar, cada usuario recibe una clave temporal y la cambia en su primer login.
- **En el prototipo el broker MQTT está en internet** (EMQX Serverless), porque Wokwi no llega a una red local. En la planta real va **dentro del Edge**, así los sensores siguen funcionando sin internet.
- **El cambio de región no es automático:** alguien corre los comandos, y los usuarios crean una clave nueva en la otra región.
- **La llave que cifra el MFA de planta no se respalda:** si se pierde el equipo, los usuarios de planta registran el MFA de nuevo (`usuarios.py resetear-mfa`).
- **RDS no tiene respaldo propio:** los umbrales se copian a DynamoDB y van en el respaldo, pero un RDS nuevo parte con los valores de fábrica y hay que revisarlos.
