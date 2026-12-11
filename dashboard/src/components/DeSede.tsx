import { useContext, type ReactNode } from 'react'
import type { LocalId } from '../api'
import { DatoViejo, EstadoSedes, marcaVieja } from './datoViejo'

// Envuelve las tarjetas de una sede: si esa sede no está enviando datos, se ven atenuadas.
export function DeSede({ local, children }: { local: LocalId; children: ReactNode }) {
  const estado = useContext(EstadoSedes)
  return <DatoViejo.Provider value={marcaVieja(estado, local)}>{children}</DatoViejo.Provider>
}
