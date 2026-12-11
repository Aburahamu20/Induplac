// Dato viejo (tarea 59, revisión de diseño con Gemini): cuando una sede no está enviando
// datos a la nube, el dashboard de la nube muestra su último dato conocido. Para que nadie
// lo confunda con un valor en vivo, sus tarjetas se ven atenuadas y dicen de cuándo es.
// En el dashboard de planta (origen "edge") no aplica: ahí los datos siguen en vivo.

import { createContext } from 'react'
import type { EstadoRespuesta, LocalId } from '../api'

// Estado de las sedes (lo entrega App, que ya lo consulta cada pocos segundos)
export const EstadoSedes = createContext<EstadoRespuesta | null>(null)
// Marca de la sede de la tarjeta, ej. "Último dato 14:05" (undefined = en vivo)
export const DatoViejo = createContext<string | undefined>(undefined)

export function marcaVieja(estado: EstadoRespuesta | null, local: LocalId): string | undefined {
  if (!estado || estado.origen === 'edge') return undefined
  const l = estado.locales.find((x) => x.local_id === local)
  if (!l || l.enlace !== 'offline') return undefined
  if (!l.ultimo_dato) return 'Sin datos recibidos'
  const d = new Date(l.ultimo_dato)
  const zona = { timeZone: 'America/Santiago' } as const
  const hoy = d.toLocaleDateString('es-CL', zona) === new Date().toLocaleDateString('es-CL', zona)
  const hora = d.toLocaleTimeString('es-CL', { ...zona, hour: '2-digit', minute: '2-digit', hourCycle: 'h23' })
  return `Último dato ${hoy ? hora : `${d.toLocaleDateString('es-CL', { ...zona, day: '2-digit', month: '2-digit' })} ${hora}`}`
}
