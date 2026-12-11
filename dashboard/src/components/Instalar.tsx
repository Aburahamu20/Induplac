// Página para instalar la app (tarea 62): …/index.html#instalar
// Se abre sin iniciar sesión, para poder compartir el link o el QR con cualquiera del equipo.
// Reconoce el dispositivo: en Android instala con un botón; en iPhone muestra los pasos
// (Apple no deja instalar desde un botón); en el computador muestra el QR para el celular.

import QRCode from 'qrcode'
import { useEffect, useState, type ReactNode } from 'react'
import { esApp, escuchar, instalar, LINK_INSTALAR, plataforma, puedeInstalarConBoton, recienInstalada } from '../instalar'

const ICONO_COMPARTIR = (
  <svg viewBox="0 0 24 24" className="inline h-5 w-5 align-[-4px]" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" aria-label="Compartir">
    <path d="M12 3v12M8 7l4-4 4 4" />
    <path d="M6 11H5a1 1 0 0 0-1 1v8a1 1 0 0 0 1 1h14a1 1 0 0 0 1-1v-8a1 1 0 0 0-1-1h-1" />
  </svg>
)
const ICONO_AGREGAR = (
  <svg viewBox="0 0 24 24" className="inline h-5 w-5 align-[-4px]" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" aria-label="Agregar">
    <rect x="4" y="4" width="16" height="16" rx="3" />
    <path d="M12 8v8M8 12h8" />
  </svg>
)

function Paso({ n, children }: { n: number; children: ReactNode }) {
  return (
    <li className="flex gap-3">
      <span className="grid h-7 w-7 shrink-0 place-items-center rounded-full bg-oficinas/20 text-sm font-bold text-oficinas">{n}</span>
      <p className="pt-0.5">{children}</p>
    </li>
  )
}

function Caja({ children }: { children: ReactNode }) {
  return <div className="rounded-xl border border-borde bg-panel p-5">{children}</div>
}

export function Instalar({ volver }: { volver: () => void }) {
  const [, refrescar] = useState(0)
  const [qr, setQr] = useState<string | null>(null)
  const [aceptada, setAceptada] = useState(false)
  const disp = plataforma()
  const link = LINK_INSTALAR()

  useEffect(() => escuchar(() => refrescar((n) => n + 1)), [])
  useEffect(() => {
    QRCode.toDataURL(link, { margin: 1, width: 240 }).then(setQr).catch(() => setQr(null))
  }, [link])

  const botonListo = puedeInstalarConBoton()
  const lista = aceptada || recienInstalada()

  let contenido: ReactNode
  if (esApp()) {
    contenido = (
      <Caja>
        <p className="text-lg font-bold text-ok">✓ Ya estás usando la app</p>
        <p className="mt-1 text-tinta-2">Puedes compartir este link o el QR con otra persona del equipo.</p>
      </Caja>
    )
  } else if (lista) {
    contenido = (
      <Caja>
        <p className="text-lg font-bold text-ok">✓ App instalada</p>
        <p className="mt-1 text-tinta-2">Búscala en tu pantalla de inicio con el nombre <b className="text-tinta">Induplac</b> y ábrela desde ahí.</p>
      </Caja>
    )
  } else if (disp === 'android' || (disp === 'computador' && botonListo)) {
    contenido = (
      <Caja>
        {botonListo ? (
          <button
            onClick={async () => setAceptada(await instalar())}
            className="w-full rounded-lg bg-oficinas px-4 py-4 text-lg font-bold text-white hover:brightness-110"
          >
            📲 Instalar app
          </button>
        ) : (
          <p className="rounded-lg border border-borde px-4 py-3 text-center text-tinta-2">
            Preparando el botón… toca la pantalla y espera unos segundos.
          </p>
        )}
        <p className="mt-4 text-sm text-tinta-2">¿No aparece el botón? Hazlo desde el navegador:</p>
        <ol className="mt-2 grid gap-2 text-sm">
          <Paso n={1}>
            En <b>Chrome</b>: toca <b>⋮</b> (arriba a la derecha) → <b>Instalar aplicación</b>.
          </Paso>
          <Paso n={2}>
            En <b>Samsung Internet</b>: toca el ícono <b>⬇</b> de la barra de direcciones → <b>Instalar</b>.
          </Paso>
        </ol>
      </Caja>
    )
  } else if (disp === 'android-dentro-de-app') {
    contenido = (
      <Caja>
        <p className="font-bold text-aviso">Abriste el link dentro de otra app</p>
        <p className="mt-1 text-tinta-2">Desde aquí no se puede instalar. Toca <b className="text-tinta">⋮</b> y elige <b className="text-tinta">Abrir en Chrome</b> (o en el navegador).</p>
      </Caja>
    )
  } else if (disp === 'iphone') {
    contenido = (
      <Caja>
        <ol className="grid gap-4">
          <Paso n={1}>
            Abre este link en <b>Safari</b>. Si lo abriste desde WhatsApp u otra app, toca el ícono de Safari o “Abrir en Safari”.
          </Paso>
          <Paso n={2}>
            Toca <b>Compartir</b> {ICONO_COMPARTIR} (abajo). Si no lo ves, toca primero <b>•••</b>.
          </Paso>
          <Paso n={3}>
            Baja y toca <b>Agregar a pantalla de inicio</b> {ICONO_AGREGAR}. Deja activado <b>Abrir como app web</b>.
          </Paso>
          <Paso n={4}>
            Toca <b>Agregar</b> y abre <b>Induplac</b> desde tu pantalla de inicio.
          </Paso>
        </ol>
        <p className="mt-4 text-xs text-tinta-3">Apple no permite instalar apps web con un botón; por eso son estos pasos.</p>
      </Caja>
    )
  } else {
    contenido = (
      <Caja>
        <p className="font-bold">Escanea el código con la cámara de tu celular</p>
        <p className="mt-1 text-sm text-tinta-2">Se abre esta misma página en el celular, con los pasos para Android o iPhone.</p>
      </Caja>
    )
  }

  return (
    <div className="mx-auto grid min-h-dvh max-w-md content-start gap-5 px-5 pb-[calc(2rem+env(safe-area-inset-bottom))] pt-8">
      <header className="flex items-center gap-3">
        <img src={`${import.meta.env.BASE_URL}logo.png`} alt="" className="h-10 w-auto" />
        <div>
          <h1 className="font-display text-2xl font-bold leading-tight">Instala la app</h1>
          <p className="text-sm text-tinta-2">Induplac · Panel IoT</p>
        </div>
      </header>

      <p className="text-tinta-2">
        Revisa tus sedes y alertas desde el celular, como una app: con su ícono y a pantalla completa. No ocupa espacio como una app de la tienda.
      </p>

      {contenido}

      {qr && (disp === 'computador' || esApp() || lista) && (
        <div className="grid justify-items-center gap-2 rounded-xl border border-borde bg-panel p-5">
          <img src={qr} alt="Código QR para instalar la app" className="h-60 w-60 rounded-lg bg-white p-2" />
          <p className="break-all text-center text-xs text-tinta-3">{link}</p>
        </div>
      )}

      <button onClick={volver} className="justify-self-center text-sm text-tinta-2 underline hover:text-tinta">
        Ir al panel
      </button>
    </div>
  )
}
