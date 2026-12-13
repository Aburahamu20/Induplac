// Lambda induplac-avisos (Node.js 22): manda los avisos al celular con Web Push.
//   - { tipo: 'alerta', alerta }  → la invoca induplac-api cuando se guarda una alerta NUEVA (tarea 60)
//   - evento de EventBridge (cada 5 min) → revisa si alguna sede quedó sin conexión o volvió (tarea 61)
//
// Variables de entorno:
//   VAPID_PUBLICA, VAPID_PRIVADA  llaves VAPID (la privada SOLO aquí, nunca en el repo)
//   VAPID_CONTACTO                mailto: del equipo (lo exige el estándar Web Push)
//   TABLA_AVISOS                  (por defecto induplac-avisos): suscripciones + estado del enlace
//   TABLA_INTERVALOS              (por defecto induplac-intervalos)
//   MINUTOS_DESCONECTADO          (por defecto 30, igual que GET /api/estado)

import { DynamoDBClient } from '@aws-sdk/client-dynamodb'
import { DeleteCommand, DynamoDBDocumentClient, GetCommand, PutCommand, QueryCommand, ScanCommand } from '@aws-sdk/lib-dynamodb'
import * as webpush from 'web-push'
import { avisoAlerta, avisoEnlace, destinatarios, estaCaida, SEDES, suscripcionVencida, transicion } from './logica.mjs'

const db = DynamoDBDocumentClient.from(new DynamoDBClient({}))
const T_AVI = process.env.TABLA_AVISOS ?? 'induplac-avisos'
const T_INT = process.env.TABLA_INTERVALOS ?? 'induplac-intervalos'
const MINUTOS = Number(process.env.MINUTOS_DESCONECTADO ?? 30)

webpush.setVapidDetails(process.env.VAPID_CONTACTO ?? 'mailto:equipo@induplac.cl', process.env.VAPID_PUBLICA, process.env.VAPID_PRIVADA)

async function suscripciones() {
  const items = []
  let desde
  do {
    const r = await db.send(
      new ScanCommand({ TableName: T_AVI, FilterExpression: 'tipo = :t', ExpressionAttributeValues: { ':t': 'suscripcion' }, ExclusiveStartKey: desde }),
    )
    items.push(...(r.Items ?? []))
    desde = r.LastEvaluatedKey
  } while (desde)
  return items
}

async function enviar(local, aviso) {
  const lista = destinatarios(await suscripciones(), local)
  let enviados = 0
  for (const s of lista) {
    try {
      // TTL 1 h: si el celular está apagado, el aviso le llega al prenderlo (si no pasó más de 1 h)
      await webpush.sendNotification(JSON.parse(s.suscripcion), JSON.stringify(aviso), { TTL: 3600, urgency: 'high' })
      enviados += 1
    } catch (e) {
      if (suscripcionVencida(e.statusCode)) await db.send(new DeleteCommand({ TableName: T_AVI, Key: { id: s.id } }))
      else console.log('ERROR_ENVIO', s.usuario, e.statusCode, e.body ?? e.message)
    }
  }
  console.log('AVISO', aviso.tag, `${enviados}/${lista.length}`)
  return enviados
}

async function ultimoDato(local) {
  const r = await db.send(
    new QueryCommand({
      TableName: T_INT,
      KeyConditionExpression: 'local_id = :l',
      ExpressionAttributeValues: { ':l': local },
      ScanIndexForward: false,
      Limit: 1,
    }),
  )
  const u = r.Items?.[0]
  return u ? (u.recibido_en ?? u.inicio_intervalo) : null
}

async function revisarSedes(ahora = new Date()) {
  const resultado = {}
  for (const local of Object.keys(SEDES)) {
    const ultimo = await ultimoDato(local)
    const caida = estaCaida(ultimo, ahora, MINUTOS)
    const id = `estado#${local}`
    const antes = (await db.send(new GetCommand({ TableName: T_AVI, Key: { id } }))).Item
    const cambio = transicion(antes?.caida ?? false, caida)
    if (cambio) {
      await enviar(local, avisoEnlace(local, caida, ultimo))
      await db.send(new PutCommand({ TableName: T_AVI, Item: { id, tipo: 'estado', caida, desde: ultimo, revisado: ahora.toISOString() } }))
    }
    resultado[local] = { caida, cambio }
  }
  return resultado
}

export const handler = async (evento) => {
  if (evento?.tipo === 'alerta' && evento.alerta?.local_id) {
    return { enviados: await enviar(evento.alerta.local_id, avisoAlerta(evento.alerta)) }
  }
  // EventBridge (programado) o prueba a mano desde la consola con { "tipo": "revisar" }
  if (evento?.source === 'aws.events' || evento?.tipo === 'revisar') {
    return revisarSedes()
  }
  // Prueba a mano: { "tipo": "prueba", "local_id": "local1" } manda un aviso de ejemplo
  if (evento?.tipo === 'prueba') {
    return { enviados: await enviar(evento.local_id ?? 'local1', { titulo: '🔔 Prueba de avisos', cuerpo: 'Si ves esto, los avisos de Induplac funcionan.', url: '#resumen', tag: 'prueba' }) }
  }
  return { ignorado: true }
}
