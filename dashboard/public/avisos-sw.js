// Avisos en el celular (tareas 60 y 61). El service worker de la app (Workbox) carga este
// archivo: recibe el aviso que manda la Lambda induplac-avisos y lo muestra como notificación.
// iPhone exige mostrar SIEMPRE una notificación por cada aviso (no acepta avisos silenciosos).

self.addEventListener('push', (evento) => {
  let a = {}
  try {
    a = evento.data ? evento.data.json() : {}
  } catch {
    a = { cuerpo: evento.data ? evento.data.text() : '' }
  }
  const base = self.registration.scope
  evento.waitUntil(
    self.registration.showNotification(a.titulo || 'Induplac', {
      body: a.cuerpo || '',
      icon: base + 'icono-192.png',
      badge: base + 'icono-192.png',
      tag: a.tag || undefined, // un aviso nuevo del mismo tipo reemplaza al anterior
      renotify: Boolean(a.tag),
      data: { url: base + 'index.html' + (a.url || '') },
    }),
  )
})

// Al tocar la notificación: abre la app (o la trae al frente) en la pantalla del aviso
self.addEventListener('notificationclick', (evento) => {
  evento.notification.close()
  const url = (evento.notification.data && evento.notification.data.url) || self.registration.scope
  evento.waitUntil(
    self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then((ventanas) => {
      for (const v of ventanas) {
        if ('focus' in v) {
          v.navigate(url).catch(() => {})
          return v.focus()
        }
      }
      return self.clients.openWindow(url)
    }),
  )
})
