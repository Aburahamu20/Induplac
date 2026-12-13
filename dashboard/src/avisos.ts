// Avisos al celular (tareas 60 y 61), del lado del navegador: pedir permiso, suscribir el
// celular con la llave pública VAPID y mandarle la suscripción a la API (POST /api/avisos).

import { fuente } from './api'
import { esApp, plataforma } from './instalar'

const LLAVE_PUBLICA: string | undefined = import.meta.env.VITE_VAPID_PUBLICA

export type EstadoAvisos =
  | 'no-disponible' // simulación, Edge de planta o sin llave VAPID
  | 'instalar-primero' // iPhone: los avisos solo funcionan con la app instalada
  | 'no-soportado' // navegador sin avisos
  | 'bloqueados' // la persona los bloqueó en el navegador
  | 'apagados'
  | 'activos'

export function avisosDisponibles(): boolean {
  return Boolean(fuente.avisos && LLAVE_PUBLICA)
}

async function registro(): Promise<ServiceWorkerRegistration | null> {
  if (!('serviceWorker' in navigator)) return null
  return navigator.serviceWorker.ready
}

export async function estadoAvisos(): Promise<EstadoAvisos> {
  if (!avisosDisponibles()) return 'no-disponible'
  if (plataforma() === 'iphone' && !esApp()) return 'instalar-primero'
  if (!('PushManager' in window) || !('Notification' in window) || !('serviceWorker' in navigator)) return 'no-soportado'
  if (Notification.permission === 'denied') return 'bloqueados'
  const r = await registro()
  const sub = await r?.pushManager.getSubscription()
  return sub && Notification.permission === 'granted' ? 'activos' : 'apagados'
}

// La llave VAPID viene en base64url; el navegador la pide en bytes
function bytes(base64url: string): Uint8Array<ArrayBuffer> {
  const relleno = '='.repeat((4 - (base64url.length % 4)) % 4)
  const b64 = (base64url + relleno).replace(/-/g, '+').replace(/_/g, '/')
  const txt = atob(b64)
  const salida = new Uint8Array(new ArrayBuffer(txt.length))
  for (let i = 0; i < txt.length; i++) salida[i] = txt.charCodeAt(i)
  return salida
}

// Debe llamarse desde un toque de la persona (iPhone lo exige para pedir permiso)
export async function activarAvisos(): Promise<EstadoAvisos> {
  if (!avisosDisponibles() || !fuente.avisos) return 'no-disponible'
  const permiso = await Notification.requestPermission()
  if (permiso !== 'granted') return permiso === 'denied' ? 'bloqueados' : 'apagados'
  const r = await registro()
  if (!r) return 'no-soportado'
  const sub =
    (await r.pushManager.getSubscription()) ??
    (await r.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey: bytes(LLAVE_PUBLICA!) }))
  await fuente.avisos.suscribir(sub.toJSON())
  return 'activos'
}

export async function desactivarAvisos(): Promise<EstadoAvisos> {
  const r = await registro()
  const sub = await r?.pushManager.getSubscription()
  if (sub) {
    await fuente.avisos?.cancelar(sub.endpoint).catch(() => {})
    await sub.unsubscribe()
  }
  return 'apagados'
}
