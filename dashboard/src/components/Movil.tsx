// Piezas de la app para celular (tarea 59). Solo se ven en pantallas chicas (bajo `lg`);
// en el computador el dashboard queda igual, con su menú lateral.

import { fuente, type Alerta, type EstadoLocal, type LocalId } from '../api'
import { usePolling } from '../hooks/usePolling'
import { useSesion } from '../auth/sesion'
import { ENTRADAS, estadoCorto, ICONOS, NOMBRE_CORTO, pestanasMovil, SEDE, type Pantalla } from './pantallas'

const MAS = (
  <svg viewBox="0 0 24 24" className="h-[1.125rem] w-[1.125rem]" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" aria-hidden>
    <path d="M4 6h16M4 12h16M4 18h16" />
  </svg>
)


export function BarraMovil({
  actual,
  ir,
  alertasActivas,
  abrirMenu,
}: {
  actual: Pantalla | undefined
  ir: (p: Pantalla) => void
  alertasActivas: number
  abrirMenu: () => void
}) {
  const ctx = useSesion()
  const pestanas = pestanasMovil(ENTRADAS.filter((e) => e.visible(ctx)))
  const enMas = !!actual && !pestanas.includes(actual)
  const boton = 'relative flex flex-1 flex-col items-center gap-0.5 py-2 text-[0.6875rem]'

  return (
    <nav className="fixed inset-x-0 bottom-0 z-30 flex border-t border-borde bg-panel/95 pb-[env(safe-area-inset-bottom)] backdrop-blur lg:hidden" aria-label="Navegación principal">
      {pestanas.map((id) => {
        const activa = actual === id
        return (
          <button key={id} onClick={() => ir(id)} className={`${boton} ${activa ? 'font-bold text-oficinas' : 'text-tinta-2'}`} aria-current={activa ? 'page' : undefined}>
            {ICONOS[id]}
            {NOMBRE_CORTO[id] ?? ENTRADAS.find((e) => e.id === id)?.nombre}
            {id === 'alertas' && alertasActivas > 0 && (
              <span className="absolute left-1/2 top-1 ml-1.5 min-w-4 rounded-full bg-critico px-1 text-center text-[0.625rem] font-bold leading-4 text-white">
                {alertasActivas}
              </span>
            )}
          </button>
        )
      })}
      <button onClick={abrirMenu} className={`${boton} ${enMas ? 'font-bold text-oficinas' : 'text-tinta-2'}`}>
        {MAS}
        Más
      </button>
    </nav>
  )
}

const TONO = {
  ok: 'border-ok/40 text-ok',
  aviso: 'border-aviso/40 text-aviso',
  critico: 'border-critico/50 text-critico',
}
const PUNTO = { ok: 'bg-ok', aviso: 'bg-aviso', critico: 'bg-critico' }

// Lo primero que ve un jefe o admin al abrir la app: cómo está cada una de sus sedes
// (si llegan los datos y cuántas alertas activas tiene), y un toque lleva a esa sede.
export function ResumenRapido({
  locales,
  alertas,
  ir,
}: {
  locales: EstadoLocal[]
  alertas: Alerta[]
  ir: (p: Pantalla) => void
}) {
  const ctx = useSesion()
  // Alertas ya reconocidas: no cuentan como activas, pero el valor puede seguir alto
  const { datos: reconocidas } = usePolling(() => fuente.alertas({ estado: 'reconocida' }), 15_000)
  if (!locales.length) return null
  const pantallaDe: Record<LocalId, Pantalla> = { local1: 'planta', local2: 'oficinas' }

  return (
    <section className={`mb-5 grid gap-2 lg:hidden ${locales.length > 1 ? 'grid-cols-2' : 'grid-cols-1'}`} aria-label="Estado rápido de las sedes">
      {locales.map((l) => {
        const enlace = estadoCorto(l)
        const suyas = alertas.filter((a) => a.local_id === l.local_id)
        const criticas = suyas.filter((a) => a.nivel === 'critico').length
        const vistas = (reconocidas ?? []).filter((a) => a.local_id === l.local_id).length
        const tono = criticas > 0 ? 'critico' : suyas.length > 0 || enlace.tono === 'aviso' ? 'aviso' : 'ok'
        const destino = pantallaDe[l.local_id]
        const puedeIr = ENTRADAS.some((e) => e.id === destino && e.visible(ctx))
        return (
          <button
            key={l.local_id}
            onClick={() => puedeIr && ir(destino)}
            disabled={!puedeIr}
            className={`rounded-lg border bg-panel px-3 py-2.5 text-left ${TONO[tono]}`}
          >
            <p className="flex items-center gap-1.5 text-sm font-bold text-tinta">
              <span className={`h-2 w-2 rounded-full ${PUNTO[tono]} ${tono !== 'ok' ? 'latido' : ''}`} />
              {SEDE[l.local_id]}
            </p>
            <p className="mt-1 text-xs">
              {suyas.length === 0 ? 'Sin alertas activas' : `${suyas.length} alerta${suyas.length > 1 ? 's' : ''}${criticas ? ` · ${criticas} crítica${criticas > 1 ? 's' : ''}` : ''}`}
              {vistas > 0 && <span className="text-tinta-2"> · {vistas} reconocida{vistas > 1 ? 's' : ''}</span>}
            </p>
            <p className="text-xs text-tinta-2">{enlace.marca ?? 'Datos al día'}</p>
          </button>
        )
      })}
    </section>
  )
}
