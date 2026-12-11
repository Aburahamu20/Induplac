import { StrictMode } from 'react'
import { createRoot } from 'react-dom/client'
import '@fontsource/atkinson-hyperlegible/400.css'
import '@fontsource/atkinson-hyperlegible/700.css'
import '@fontsource/barlow-semi-condensed/600.css'
import '@fontsource/barlow-semi-condensed/700.css'
import './index.css'
import { registerSW } from 'virtual:pwa-register'
import { conApp } from './instalar' // escucha desde el inicio el aviso de "se puede instalar"

import App from './App.tsx'

// La app se actualiza sola (tarea 63): busca una versión nueva al abrirla, al volver a ella
// y cada 1 hora; si la hay, la instala y recarga la página. Sin esto, tras un deploy se veía
// la versión anterior hasta abrir la app otra vez.
if (conApp) {
  registerSW({
    immediate: true,
    onRegisteredSW(_url, registro) {
      if (!registro) return
      const revisar = () => {
        if (document.visibilityState === 'visible' && navigator.onLine) registro.update().catch(() => {})
      }
      document.addEventListener('visibilitychange', revisar)
      setInterval(revisar, 60 * 60 * 1000)
    },
  })
}

createRoot(document.getElementById('root')!).render(
  <StrictMode>
    <App />
  </StrictMode>,
)
