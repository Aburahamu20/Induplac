// Tarjeta KPI del diseño: título, número grande, línea de estado y barra inferior.

import { useContext, type ReactNode } from 'react'
import { DatoViejo } from './datoViejo'
import { TONO_BARRA, TONO_TEXTO, type Tono } from './estilos'

interface Props {
  titulo: string
  valor: string
  unidad: string
  estado?: { texto: string; tono: Tono }
  barra?: { pct: number; tono: Tono }
  alerta?: boolean
  children?: ReactNode
}

export function KpiCard({ titulo, valor, unidad, estado, barra, alerta, children }: Props) {
  const viejo = useContext(DatoViejo)
  // Borde rojo cuando la tarjeta está en nivel crítico, para que destaque igual que las sedes
  const borde = alerta && !viejo ? 'border-critico/60' : 'border-borde'
  return (
    <article className={`relative flex flex-col overflow-hidden rounded-lg border bg-panel ${borde}`}>
      {viejo && (
        <p className="border-b border-borde bg-borde/40 px-3 py-1 text-[0.6875rem] font-bold text-aviso sm:px-4">{viejo}</p>
      )}
      {alerta && (
        <span className="latido absolute right-3 top-3 h-2 w-2 rounded-full bg-critico" title="Nivel crítico" />
      )}
      <div className={`flex-1 px-3 pb-3 pt-3 sm:px-4 sm:pb-4 sm:pt-3.5 ${viejo ? 'opacity-50' : ''}`}>
        <h3 className="text-xs text-tinta-2 sm:text-sm">{titulo}</h3>
        <p className="mt-2 flex items-baseline gap-1.5">
          <span className="text-2xl font-bold tabular-nums tracking-tight sm:text-3xl">{valor}</span>
          <span className="text-sm text-tinta-2">{unidad}</span>
        </p>
        {estado && <p className={`mt-1.5 text-xs sm:text-sm ${TONO_TEXTO[estado.tono]}`}>{estado.texto}</p>}
        {children}
      </div>
      {barra && !viejo && (
        <div className="h-1 w-full bg-borde/70">
          <div
            className={`h-full rounded-r-full transition-[width] duration-700 ${TONO_BARRA[barra.tono]}`}
            style={{ width: `${Math.max(2, Math.min(100, barra.pct))}%` }}
          />
        </div>
      )}
    </article>
  )
}
