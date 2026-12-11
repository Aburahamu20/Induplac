// Gráficos del histórico (contrato §3.6), con Chart.js.
// Cada sede tiene SIEMPRE el mismo color en todos los gráficos.

import {
  BarElement,
  CategoryScale,
  Chart as ChartJS,
  Filler,
  Legend,
  LinearScale,
  LineElement,
  PointElement,
  Tooltip,
  type ChartOptions,
} from 'chart.js'
import { Bar, Line } from 'react-chartjs-2'
import { fuente, type LocalId, type PuntoHistorico } from '../api'
import { usePolling } from '../hooks/usePolling'
import { SEDES } from './estilos'

ChartJS.register(CategoryScale, LinearScale, PointElement, LineElement, BarElement, Filler, Tooltip, Legend)

ChartJS.defaults.color = '#a3aab6'
ChartJS.defaults.font.family = '"Atkinson Hyperlegible", system-ui, sans-serif'
ChartJS.defaults.borderColor = '#2a2f39'
ChartJS.defaults.font.size = 14 // va a la par con la letra más grande del panel

const hora = (iso: string) =>
  new Date(iso).toLocaleTimeString('es-CL', { timeZone: 'America/Santiago', hour: '2-digit', minute: '2-digit', hour12: false })

const diaCorto = (iso: string) => {
  const d = new Date(iso)
  const txt = d.toLocaleDateString('es-CL', { timeZone: 'America/Santiago', weekday: 'short' }).replace('.', '')
  return txt.charAt(0).toUpperCase() + txt.slice(1)
}

const esHoy = (iso: string) =>
  new Date(iso).toLocaleDateString('es-CL', { timeZone: 'America/Santiago' }) ===
  new Date().toLocaleDateString('es-CL', { timeZone: 'America/Santiago' })

function base(unidad: string): ChartOptions<'line' | 'bar'> {
  return {
    responsive: true,
    maintainAspectRatio: false,
    animation: { duration: 400 },
    interaction: { mode: 'index', intersect: false },
    plugins: {
      legend: { position: 'top', labels: { usePointStyle: true, pointStyle: 'circle', boxWidth: 8, boxHeight: 8 } },
      tooltip: {
        backgroundColor: '#0d0f13',
        borderColor: '#2a2f39',
        borderWidth: 1,
        padding: 10,
        callbacks: {
          label: (c) => ` ${c.dataset.label}: ${Number(c.parsed.y).toLocaleString('es-CL', { maximumFractionDigits: 1 })} ${unidad}`,
        },
      },
    },
    scales: {
      x: { grid: { color: 'rgba(42,47,57,0.6)' }, ticks: { maxRotation: 0, autoSkipPadding: 16 } },
      y: {
        beginAtZero: true,
        grid: { color: 'rgba(42,47,57,0.6)' },
        ticks: { callback: (v) => `${v} ${unidad}` },
      },
    },
  }
}

// Junta las series de varias sedes en un solo eje de tiempo. Antes se usaban las horas de la
// primera serie y los valores se emparejaban por posición: si una sede tenía menos datos (por
// ejemplo, Wokwi recién partiendo en Oficinas), el gráfico del Resumen quedaba con un solo punto
// o con valores en la hora equivocada. Donde una sede no tiene dato queda un hueco (null).
function alinear(series: { puntos: PuntoHistorico[] }[], valor: (p: PuntoHistorico) => number | null | undefined) {
  const inicios = [...new Set(series.flatMap((s) => s.puntos.map((p) => p.inicio)))].sort(
    (a, b) => new Date(a).getTime() - new Date(b).getTime(),
  )
  const valores = series.map((s) => {
    const porInicio = new Map(s.puntos.map((p) => [new Date(p.inicio).getTime(), valor(p) ?? null]))
    return inicios.map((i) => porInicio.get(new Date(i).getTime()) ?? null)
  })
  return { inicios, valores }
}

export function Panel({ titulo, children, className = '' }: { titulo: string; children: React.ReactNode; className?: string }) {
  return (
    <section className={`rounded-lg border border-borde bg-panel p-4 ${className}`}>
      <h3 className="mb-2 text-sm font-bold">{titulo}</h3>
      {children}
    </section>
  )
}

// Energía: últimas 8 horas, promedio cada 15 min
export function GraficoEnergia({ locales }: { locales: LocalId[] }) {
  const { datos } = usePolling(
    () => {
      const hasta = new Date()
      const desde = new Date(hasta.getTime() - 8 * 3_600_000)
      return fuente.historico({
        local_ids: locales,
        variable: 'energia_kw',
        desde: desde.toISOString(),
        hasta: hasta.toISOString(),
        agrupacion: '15min',
      })
    },
    60_000,
    [locales.join()],
  )

  const { inicios, valores } = alinear(datos?.series ?? [], (p) => p.promedio)
  return (
    <Panel titulo="Consumo eléctrico — últimas 8 horas (kW, promedio cada 15 min)">
      <div className="h-64">
        <Line
          options={base('kW') as ChartOptions<'line'>}
          data={{
            labels: inicios.map(hora),
            datasets:
              datos?.series.map((s, i) => ({
                label: SEDES[s.local_id].nombre,
                data: valores[i],
                spanGaps: true, // une la línea si falta un intervalo suelto
                borderColor: SEDES[s.local_id].color,
                backgroundColor: `${SEDES[s.local_id].color}1f`,
                fill: true, // las dos sedes con área (antes Oficinas se veía solo como línea)
                borderWidth: 2,
                tension: 0.3,
                // Con un solo dato no hay línea que dibujar: se muestra el punto (ej. Wokwi recién partiendo)
                pointRadius: valores[i].filter((v) => v !== null).length < 2 ? 4 : 0,
                pointHoverRadius: 5,
                pointBackgroundColor: SEDES[s.local_id].color,
                pointBorderColor: '#1a1d24',
                pointBorderWidth: 2,
              })) ?? [],
          }}
        />
      </div>
    </Panel>
  )
}

// Agua: total por día de los últimos 5 días
export function GraficoAgua({ locales }: { locales: LocalId[] }) {
  const { datos } = usePolling(
    () => {
      const hasta = new Date()
      const desde = new Date(hasta.getTime() - 4 * 86_400_000)
      return fuente.historico({
        local_ids: locales,
        variable: 'agua_m3_dia',
        desde: desde.toISOString(),
        hasta: hasta.toISOString(),
        agrupacion: 'dia',
      })
    },
    60_000,
    [locales.join()],
  )

  const { inicios, valores } = alinear(datos?.series ?? [], (p) => p.total)
  const etiquetas = inicios.map((i) => (esHoy(i) ? `${diaCorto(i)} (hoy)` : diaCorto(i)))
  const opciones = base('m³') as ChartOptions<'bar'>
  return (
    <Panel titulo="Agua consumida por día (m³)">
      <div className="h-64">
        <Bar
          options={{ ...opciones, interaction: { mode: 'index', intersect: false } }}
          data={{
            labels: etiquetas,
            datasets:
              datos?.series.map((s, i) => ({
                label: SEDES[s.local_id].nombre,
                data: valores[i],
                backgroundColor: SEDES[s.local_id].color,
                borderRadius: { topLeft: 4, topRight: 4 },
                borderSkipped: 'bottom' as const,
                borderColor: '#1a1d24',
                borderWidth: { left: 2, right: 2 },
                maxBarThickness: 36,
              })) ?? [],
          }}
        />
      </div>
    </Panel>
  )
}
