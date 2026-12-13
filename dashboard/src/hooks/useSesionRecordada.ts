// Mantener la sesión iniciada (tarea 67): al abrir la app con el token vencido la restaura
// con el refresh token, y mientras está abierta la renueva sola antes de que venza.

import { useCallback, useEffect, useState } from 'react'
import { authCognito, type Sesion } from '../auth'

const ANTES_MS = 5 * 60_000 // renovar 5 min antes de que venza el token (dura 1 h)
const REINTENTO_MS = 60_000 // sin internet: reintentar cada 1 min

export function useSesionRecordada(sesion: Sesion | null, aplicar: (s: Sesion | null) => void) {
  // Al abrir: sin sesión válida pero con una recordada → "Abriendo tu sesión…"
  const [restaurando, setRestaurando] = useState(() => !sesion && Boolean(authCognito?.hayRecordatorio()))

  const renovar = useCallback(async () => {
    if (!authCognito?.hayRecordatorio()) return 'sin-recordar' as const
    try {
      aplicar(await authCognito.renovar()) // null = hay que entrar de nuevo
      return 'ok' as const
    } catch {
      return 'sin-internet' as const
    }
  }, [aplicar])

  useEffect(() => {
    if (!restaurando) return
    renovar().finally(() => setRestaurando(false))
  }, [restaurando, renovar])

  useEffect(() => {
    if (!sesion || !authCognito?.hayRecordatorio()) return
    let reloj: ReturnType<typeof setTimeout>
    const programar = (ms: number) => {
      clearTimeout(reloj)
      reloj = setTimeout(async () => {
        if ((await renovar()) === 'sin-internet') programar(REINTENTO_MS)
      }, Math.max(ms, 0))
    }
    programar(new Date(sesion.expira).getTime() - Date.now() - ANTES_MS)
    // El celular congela los relojes con la app en segundo plano: al volver se revisa de nuevo
    const alVolver = () => {
      if (document.visibilityState === 'visible' && new Date(sesion.expira).getTime() - Date.now() < ANTES_MS) programar(0)
    }
    document.addEventListener('visibilitychange', alVolver)
    return () => {
      clearTimeout(reloj)
      document.removeEventListener('visibilitychange', alVolver)
    }
  }, [sesion, renovar])

  return restaurando
}
