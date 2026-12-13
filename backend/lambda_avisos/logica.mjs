// Lógica de los avisos, sin AWS (se prueba con `npm test`).

export const SEDES = { local1: 'Planta', local2: 'Oficinas' }

const VARIABLES = {
  energia_kw: ['Consumo eléctrico', 'kW', 1],
  energia_climatizacion_kw: ['Climatización', 'kW', 1],
  energia_iluminacion_kw: ['Iluminación', 'kW', 1],
  agua_m3h: ['Caudal de agua', 'm³/h', 2],
  agua_m3_dia: ['Agua consumida hoy', 'm³', 2],
  uv_index: ['Índice UV', 'UVI', 1],
}

const numero = (v, dec) => Number(v).toLocaleString('es-CL', { minimumFractionDigits: dec, maximumFractionDigits: dec })

const horaChile = (iso) =>
  new Date(iso).toLocaleTimeString('es-CL', { timeZone: 'America/Santiago', hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })

// Lo que se ve en la notificación de una alerta nueva
export function avisoAlerta(a) {
  const [nombre, unidad, dec] = VARIABLES[a.variable] ?? [a.variable, '', 1]
  return {
    titulo: `🔴 Alerta crítica · ${SEDES[a.local_id] ?? a.local_id}`,
    cuerpo: `${nombre}: ${numero(a.valor, dec)} ${unidad} (umbral ${numero(a.umbral, dec)} ${unidad})`.trim(),
    url: '#alertas',
    tag: `alerta-${a.local_id}-${a.variable}`, // una nueva del mismo tipo reemplaza a la anterior
  }
}

export function avisoEnlace(local, caido, desdeIso) {
  const sede = SEDES[local] ?? local
  return caido
    ? {
        titulo: `📡 ${sede} sin conexión`,
        cuerpo: desdeIso
          ? `No llegan datos desde las ${horaChile(desdeIso)}. La sede sigue funcionando con el Edge; los datos se suben al volver.`
          : 'No han llegado datos de esta sede.',
        url: '#estado',
        tag: `enlace-${local}`,
      }
    : {
        titulo: `✅ ${sede} volvió a conectarse`,
        cuerpo: 'Los datos vuelven a llegar a la nube.',
        url: '#estado',
        tag: `enlace-${local}`,
      }
}

// ¿La sede está sin conexión? Misma regla que GET /api/estado (MINUTOS_DESCONECTADO).
export function estaCaida(ultimoIso, ahora, minutos) {
  if (!ultimoIso) return true
  return ahora.getTime() - new Date(ultimoIso).getTime() > minutos * 60_000
}

// Cambio de estado del enlace: solo se avisa al pasar de conectada a caída y al volver (una vez).
export function transicion(antesCaida, ahoraCaida) {
  if (ahoraCaida && !antesCaida) return 'cayo'
  if (!ahoraCaida && antesCaida) return 'volvio'
  return null
}

// A quiénes les corresponde un aviso de esta sede
export const destinatarios = (suscripciones, local) => suscripciones.filter((s) => (s.locales ?? []).includes(local))

// Códigos con los que el servicio de avisos dice que ese celular ya no existe (se borra)
export const suscripcionVencida = (statusCode) => statusCode === 404 || statusCode === 410
