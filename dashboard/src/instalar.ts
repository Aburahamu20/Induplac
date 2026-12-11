// Instalación de la app (tarea 62). Chrome y Samsung Internet avisan con el evento
// `beforeinstallprompt` que la app se puede instalar; lo guardamos apenas carga la página
// (puede llegar antes de que se abra la pantalla de instalación) para usarlo en el botón.
// Safari (iPhone) no tiene ese evento: ahí se muestran los pasos a mano.

interface EventoInstalar extends Event {
  prompt: () => Promise<void>
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed' }>
}

// El dashboard de planta (servido por el Edge) no es app: ahí no se ofrece instalar
export const conApp = import.meta.env.MODE !== 'planta'

let evento: EventoInstalar | null = null
let instalada = false
const oyentes = new Set<() => void>()
const avisar = () => oyentes.forEach((f) => f())

if (typeof window !== 'undefined') {
  window.addEventListener('beforeinstallprompt', (e) => {
    e.preventDefault() // no mostrar el aviso automático; lo abre nuestro botón
    evento = e as EventoInstalar
    avisar()
  })
  window.addEventListener('appinstalled', () => {
    evento = null
    instalada = true
    avisar()
  })
}

export function escuchar(f: () => void): () => void {
  oyentes.add(f)
  return () => oyentes.delete(f)
}

export const puedeInstalarConBoton = () => evento !== null
export const recienInstalada = () => instalada

// Abre el aviso de instalación del navegador. Devuelve true si la persona aceptó.
export async function instalar(): Promise<boolean> {
  if (!evento) return false
  const e = evento
  evento = null
  await e.prompt()
  const { outcome } = await e.userChoice
  avisar()
  return outcome === 'accepted'
}

// ¿Se está usando ya como app instalada (pantalla completa, sin el navegador)?
export function esApp(): boolean {
  return (
    window.matchMedia('(display-mode: standalone)').matches ||
    (navigator as Navigator & { standalone?: boolean }).standalone === true
  )
}

export type Plataforma = 'iphone' | 'android' | 'android-dentro-de-app' | 'computador'

export function plataforma(): Plataforma {
  const ua = navigator.userAgent
  // iPad moderno se presenta como Mac, pero tiene pantalla táctil
  if (/iPhone|iPad|iPod/.test(ua) || (/Macintosh/.test(ua) && navigator.maxTouchPoints > 1)) return 'iphone'
  if (/Android/.test(ua)) {
    // Navegadores dentro de WhatsApp, Instagram, Facebook o Gmail: no permiten instalar
    if (/; wv\)|FBAN|FBAV|Instagram|WhatsApp|GSA\//.test(ua)) return 'android-dentro-de-app'
    return 'android'
  }
  return 'computador'
}

export const LINK_INSTALAR = () => `${location.origin}${location.pathname}#instalar`
