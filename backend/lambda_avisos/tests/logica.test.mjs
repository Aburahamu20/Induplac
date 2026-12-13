import assert from 'node:assert/strict'
import { test } from 'node:test'
import { avisoAlerta, avisoEnlace, destinatarios, estaCaida, suscripcionVencida, transicion } from '../logica.mjs'

test('aviso de alerta dice sede, variable, valor y umbral', () => {
  const a = avisoAlerta({ local_id: 'local1', variable: 'uv_index', valor: 9.5, umbral: 8 })
  assert.match(a.titulo, /Planta/)
  assert.match(a.cuerpo, /Índice UV: 9,5 UVI \(umbral 8,0 UVI\)/)
  assert.equal(a.url, '#alertas')
})

test('sede caída según minutos sin datos (misma regla que /api/estado)', () => {
  const ahora = new Date('2026-12-12T23:00:00Z')
  assert.equal(estaCaida('2026-12-12T22:45:00Z', ahora, 30), false)
  assert.equal(estaCaida('2026-12-12T22:20:00Z', ahora, 30), true)
  assert.equal(estaCaida(null, ahora, 30), true)
})

test('solo avisa al caer y al volver, una vez', () => {
  assert.equal(transicion(false, true), 'cayo')
  assert.equal(transicion(true, true), null)
  assert.equal(transicion(true, false), 'volvio')
  assert.equal(transicion(false, false), null)
})

test('aviso de enlace con la hora de Chile', () => {
  const a = avisoEnlace('local2', true, '2026-12-12T22:40:00Z')
  assert.match(a.titulo, /Oficinas sin conexión/)
  assert.match(a.cuerpo, /19:40/)
  assert.match(avisoEnlace('local2', false).titulo, /volvió/)
})

test('cada uno recibe solo sus sedes', () => {
  const subs = [{ id: 'a', locales: ['local1', 'local2'] }, { id: 'b', locales: ['local1'] }, { id: 'c', locales: ['local2'] }]
  assert.deepEqual(destinatarios(subs, 'local2').map((s) => s.id), ['a', 'c'])
})

test('404 y 410 = celular que ya no existe', () => {
  assert.ok(suscripcionVencida(410))
  assert.ok(suscripcionVencida(404))
  assert.ok(!suscripcionVencida(500))
})
