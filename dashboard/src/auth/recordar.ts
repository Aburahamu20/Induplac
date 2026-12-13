// "Mantener la sesión iniciada en este dispositivo" (tarea 67).
//
// Cognito entrega, además del token de 1 hora, un refresh token (30 días por defecto en el
// app client). Con él la app pide un token nuevo sola, sin volver a pedir clave ni MFA.
// Solo se guarda si la persona marcó la casilla. Los admins quedan con un tope más corto
// (7 días): un celular perdido de un admin no queda abierto un mes.

import type { Rol } from './tipos'

const CLAVE = 'induplac-recordar'
const DIA = 86_400_000
export const DIAS_RECORDAR = 30
export const DIAS_RECORDAR_ADMIN = 7
const ROLES_ADMIN: Rol[] = ['admin_general', 'administrador', 'admin_sede']

export interface Recordatorio {
  usuario: string
  refresh: string
  hasta: string // después de esta fecha la app ya no renueva: hay que entrar de nuevo
  mfa?: boolean
}

export const diasPara = (rol: Rol) => (ROLES_ADMIN.includes(rol) ? DIAS_RECORDAR_ADMIN : DIAS_RECORDAR)

export function hastaPara(rol: Rol, desde = Date.now()): string {
  return new Date(desde + diasPara(rol) * DIA).toISOString()
}

export function leerRecordatorio(ahora = Date.now()): Recordatorio | null {
  try {
    const r = JSON.parse(localStorage.getItem(CLAVE) ?? 'null') as Recordatorio | null
    if (r && r.refresh && new Date(r.hasta).getTime() > ahora) return r
    if (r) localStorage.removeItem(CLAVE) // venció el tope: se borra
    return null
  } catch {
    return null
  }
}

export function guardarRecordatorio(r: Recordatorio | null) {
  try {
    if (r) localStorage.setItem(CLAVE, JSON.stringify(r))
    else localStorage.removeItem(CLAVE)
  } catch {
    /* sin almacenamiento: la sesión dura lo que dura el token */
  }
}

// Casilla marcada por defecto si la app está instalada en el celular; desmarcada en un
// computador, que puede ser compartido.
export function recordarPorDefecto(): boolean {
  const instalada =
    window.matchMedia?.('(display-mode: standalone)').matches ||
    (navigator as Navigator & { standalone?: boolean }).standalone === true
  return instalada || /Android|iPhone|iPad/.test(navigator.userAgent)
}
