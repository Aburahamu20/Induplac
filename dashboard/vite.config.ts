import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { VitePWA } from 'vite-plugin-pwa'

// App para celular (PWA, tarea 58): el dashboard en la nube (S3, HTTPS) se puede instalar
// como app. El dashboard de planta (`npm run build:planta`, servido por el Edge) no la usa.
export default defineConfig(({ mode }) => ({
  plugins: [
    react(),
    tailwindcss(),
    VitePWA({
      disable: mode === 'planta',
      registerType: 'autoUpdate', // al publicar una versión nueva, la app se actualiza sola
      injectRegister: false, // el registro lo hace src/main.tsx, que además busca versiones nuevas (tarea 63)
      manifestFilename: 'manifest.json', // S3 lo sirve con el tipo correcto (.webmanifest no lo reconoce)
      includeAssets: ['favicon.png', 'apple-touch-icon.png'],
      manifest: {
        name: 'Induplac — Panel IoT',
        short_name: 'Induplac',
        description: 'Monitoreo de energía, agua, producción y alertas de las sedes de Induplac.',
        lang: 'es',
        start_url: './index.html', // el bucket S3 no sirve index.html en la raíz
        scope: './',
        display: 'standalone',
        orientation: 'portrait',
        background_color: '#111318',
        theme_color: '#111318',
        icons: [
          { src: 'icono-192.png', sizes: '192x192', type: 'image/png' },
          { src: 'icono-512.png', sizes: '512x512', type: 'image/png' },
          // Versión con más margen: Android recorta el ícono en círculo
          { src: 'icono-maskable-512.png', sizes: '512x512', type: 'image/png', purpose: 'maskable' },
        ],
      },
      workbox: {
        // Solo se guardan los archivos de la app (HTML, JS, CSS, íconos, fuentes).
        // Los datos (API Gateway) y el login (Cognito) NO se guardan: siempre se piden en vivo,
        // para no mostrar datos viejos ni guardar sesiones en el celular.
        globPatterns: ['**/*.{js,css,html,svg,png,woff2}'],
        navigateFallback: 'index.html',
        // Avisos al celular (tareas 60 y 61): recibe y muestra las notificaciones
        importScripts: ['avisos-sw.js'],
        runtimeCaching: [],
      },
    }),
  ],
}))
