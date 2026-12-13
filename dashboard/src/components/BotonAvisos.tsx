import { useEffect, useState } from 'react'
import { activarAvisos, avisosDisponibles, desactivarAvisos, estadoAvisos, type EstadoAvisos } from '../avisos'

// Botón del menú para recibir en el celular las alertas y los avisos de sede sin conexión.
export function BotonAvisos({ irAInstalar }: { irAInstalar: () => void }) {
  const [estado, setEstado] = useState<EstadoAvisos | null>(null)
  const [ocupado, setOcupado] = useState(false)
  const [problema, setProblema] = useState<string | null>(null)

  useEffect(() => {
    if (avisosDisponibles()) estadoAvisos().then(setEstado).catch(() => setEstado('no-soportado'))
  }, [])

  if (!estado || estado === 'no-disponible' || estado === 'no-soportado') return null

  const cambiar = async () => {
    setOcupado(true)
    setProblema(null)
    try {
      setEstado(estado === 'activos' ? await desactivarAvisos() : await activarAvisos())
    } catch {
      setProblema('No se pudo. Revisa tu conexión e inténtalo de nuevo.')
    } finally {
      setOcupado(false)
    }
  }

  const clase = 'mx-3 mb-3 rounded-lg border px-3 py-2 text-left text-sm'
  if (estado === 'instalar-primero') {
    return (
      <button onClick={irAInstalar} className={`${clase} border-borde text-tinta-2`}>
        🔔 Para recibir avisos en iPhone, primero <b className="text-tinta">instala la app</b>
      </button>
    )
  }
  if (estado === 'bloqueados') {
    return (
      <p className={`${clase} border-aviso/40 text-xs text-aviso`}>
        🔕 Bloqueaste los avisos. Actívalos en los ajustes del navegador o del celular (Notificaciones → Induplac).
      </p>
    )
  }
  return (
    <div className="mx-3 mb-3">
      <button
        onClick={cambiar}
        disabled={ocupado}
        className={`w-full rounded-lg border px-3 py-2 text-left text-sm font-bold disabled:opacity-60 ${
          estado === 'activos' ? 'border-ok/40 bg-ok/10 text-ok' : 'border-oficinas/40 bg-oficinas/10 text-oficinas'
        }`}
      >
        {ocupado ? 'Un momento…' : estado === 'activos' ? '🔔 Avisos activados' : '🔔 Activar avisos'}
        <span className="block text-xs font-normal text-tinta-2">
          {estado === 'activos' ? 'Alertas y sedes sin conexión. Toca para apagarlos.' : 'Te avisa al celular si hay alertas o una sede se desconecta.'}
        </span>
      </button>
      {problema && <p className="mt-1 text-xs text-critico">{problema}</p>}
    </div>
  )
}
