# Continuidad: ¿qué pasa si Induplac "no está"?

> Para la defensa del examen (16/12/2026). Responde la pregunta del profe: **¿qué pasa si se cae o se borra la nube, o si se rompe el Edge?**
> Tareas 60/61 (avisos), 65 (respaldo a us-west-2) y 66 (el Edge se restaura y reenvía). Simulacro: Felipe.

## La idea en una frase

**La nube y el Edge se respaldan mutuamente.** Si se borra AWS, la planta no se detiene y el Edge le devuelve los datos a la nube. Si se rompe el Edge, la nube tiene la copia, avisa al celular, y un Edge de repuesto se restaura solo.

## Los escenarios

| Escenario | ¿La planta sigue? | ¿Qué se pierde? | ¿Cómo vuelve? | ¿Cuánto tarda? |
|---|---|---|---|---|
| **Se corta internet** en una sede | ✅ Sí: sensores, alertas y dashboard de planta en el Edge | Nada: el Edge guarda todo como pendiente | Solo, al volver internet (sube en lotes de 50) | Automático |
| **Se cae AWS** (servicio caído) | ✅ Sí, igual que arriba | Nada | Solo, cuando AWS vuelve | Automático |
| **Se borra AWS** (cuenta, región o fin del Learner Lab) | ✅ Sí | Casi nada: datos en el respaldo diario (us-west-2) y la historia de cada Edge | Recrear la infraestructura, `restaurar_respaldo.py` y `recuperar.py reenviar` | Medido en el simulacro: ___ min solo datos |
| **Se rompe el Edge** de una sede | ❌ Esa sede no, hasta cambiarlo (la otra sí) | Lo que no cubre el buffer del ESP32 (~2 h en el diseño; 50 lecturas ≈ 4 min en Wokwi) | Se enchufa el repuesto (preparado con Ansible) y **se restaura solo** desde la nube | Medido en el simulacro: ___ min |

**Cómo se entera alguien:** a los 30 min sin datos de una sede, llega al celular "📡 Sede sin conexión", y "✅ volvió" cuando se recupera (tarea 61).

## ¿Por qué no tener la nube duplicada en otra región?

Felipe propuso tenerla duplicada en otra región. AWS define 4 estrategias de recuperación ante desastres, de la más barata a la más cara:

| Estrategia | Qué es | Vuelve en | Costo |
|---|---|---|---|
| **Respaldo y restauración** ← la nuestra | Copias de los datos en otra región; si se borra, se reconstruye | Horas | Bajo |
| Pilot light | Datos replicados en vivo, servidores apagados | Decenas de minutos | Medio |
| Warm standby | Copia chica funcionando en otra región | Minutos | Alto |
| Multi-sitio activo-activo | Todo duplicado y funcionando en 2 regiones | Casi cero | El más alto |

La guía de AWS (Well-Architected) dice que **no hay que elegir una estrategia más exigente de lo que el negocio necesita**, por el costo de la infraestructura duplicada. En Induplac, **el Edge ya mantiene la operación de la planta** aunque la nube no esté, así que la nube no necesita volver en minutos. Por eso basta con la estrategia más barata, y la idea de Felipe queda como **mejora futura**: pilot light si Induplac crece y necesita volver más rápido.

Fuentes: [AWS Well-Architected REL13-BP02](https://docs.aws.amazon.com/wellarchitected/latest/framework/rel13-bp02.html) · [Disaster recovery options in the cloud](https://docs.aws.amazon.com/whitepapers/latest/disaster-recovery-workloads-on-aws/disaster-recovery-options-in-the-cloud.html).

## Qué tenemos hecho (y dónde)

| Pieza | Para qué | Dónde |
|---|---|---|
| Edge con SQLite que **nunca borra** intervalos | La planta opera sin nube y guarda toda su historia | `edge/`, `docs/modo-offline.md` |
| **Avisos al celular** de sede sin conexión | Alguien se entera aunque nadie mire el dashboard | Tareas 60/61, `backend/README.md` §8 |
| **Respaldo diario a us-west-2** + PITR en todas las tablas | Si se borra la nube, los datos están en otra región | Tarea 65, `backend/README.md` §9 |
| `restaurar_respaldo.py` | Recrea tablas, datos y usuarios, y **mide el tiempo** | `backend/scripts/` |
| `recuperar.py reenviar` | El Edge le devuelve su historia a la nube restaurada | Tarea 66, `edge/README.md` |
| El Edge nuevo **se restaura solo** | Cambiar una Raspberry = enchufar el repuesto | Tarea 66, `edge/README.md` |
| Ansible | Deja un Edge nuevo igual a los demás con un comando | `ansible/` |

## Costos en una instalación real

- **Base local (SQLite):** gratis, de dominio público, viene con Python.
- **Edge por sede:** Raspberry Pi 5 de 4 GB (~$125.000 en Chile, dic. 2026) con SSD (las microSD se gastan con escrituras cada 5 s) y una UPS chica. **Repuesto:** una Raspberry más, preparada con Ansible.
- **Espacio:** un año de intervalos ≈ 21–35 MB y las lecturas crudas de 30 días ≈ 260 MB. Con 32 GB alcanzan años de historia y meses sin internet.
- **Respaldo en S3:** se guardan los últimos 30 días (regla de expiración del bucket). Pesa pocos MB por día.

## Simulacro (Felipe, en el Learner Lab)

Objetivo: **medir** cuánto tarda en volver, para decir números reales en el examen.

1. **Respaldo:** `induplac-respaldo` → Test `{}` → anotar registros por tabla. `restaurar_respaldo.py --revisar` debe mostrar lo mismo.
2. **Restaurar la nube** en us-west-2 sin tocar nada real: `restaurar_respaldo.py --region-destino us-west-2 --sufijo simulacro` → anotar el **TOTAL** que muestra. Borrar después las tablas `-simulacro`.
3. **Edge que se rompe:** en `edge-oficinas`, mover `edge.db` y reiniciar el servicio (pasos en `edge/README.md`). Anotar **cuánto tarda** en aparecer "historia restaurada" y revisar que el dashboard de planta muestre las últimas horas.
4. **Edge que reenvía:** `recuperar.py reenviar --desde <hace 2 días>` → anotar cuántos intervalos subió y en cuánto tiempo.
5. **Aviso de sede caída:** detener el Edge de una sede más de 30 min (o probar con `{"tipo": "revisar"}`) y confirmar que llega el aviso al celular.

| Medición | Resultado |
|---|---|
| Registros respaldados (todas las tablas) | |
| Restaurar datos en us-west-2 (TOTAL) | |
| Edge nuevo: desde que arranca hasta "historia restaurada" | |
| Reenviar 2 días de historia | |
| Aviso de sede sin conexión recibido | ☐ |

## Lo que reconocemos (y cómo lo cubriríamos)

- **Recrear la infraestructura de AWS es manual** (siguiendo `backend/README.md`). Mejora futura: infraestructura como código (CloudFormation o Terraform) para recrearla con un comando.
- **Si el Edge está caído más de lo que cubre el buffer del ESP32**, esas lecturas se pierden. Mitigación: repuesto en la sede, aviso al celular a los 30 min y SSD + UPS para que el Edge falle menos.
- **Las contraseñas de Cognito no se pueden respaldar** (AWS no las entrega): al restaurar, cada usuario recibe una clave temporal y la cambia en su primer login.
- **En el prototipo el broker MQTT está en internet** (EMQX Serverless), porque Wokwi no llega a una red local. En la planta real va **dentro del Edge**, así los sensores siguen funcionando sin internet.
