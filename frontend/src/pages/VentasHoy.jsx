import { useCallback, useEffect, useState } from 'react'
import { api, fmtSoles, motivoDe } from '../lib/api'
import { Tarjeta, BotonPrimario, Volver } from '../components/ui'


const hora = (iso) => new Date(iso).toLocaleTimeString('es-PE', { hour: '2-digit', minute: '2-digit' })
const resumenItems = (items) => items.map((it) => `${it.cantidad} ${it.nombre}`).join(', ')

// Ventas del día: ver, corregir (anular) y resumen por método de pago (cierre de caja).
export default function VentasHoy() {
  const [ventas, setVentas] = useState(null)
  const [error, setError] = useState(false)
  const [confirmar, setConfirmar] = useState(null)
  const [aviso, setAviso] = useState('')

  const cargar = useCallback(() => api.ventasHoy().then(setVentas).catch(() => setError(true)), [])
  useEffect(() => { cargar() }, [cargar])

  useEffect(() => {
    if (!aviso) return
    const t = setTimeout(() => setAviso(''), 2400)
    return () => clearTimeout(t)
  }, [aviso])

  async function anular(id) {
    try {
      await api.anularVenta(id)
      setConfirmar(null)
      await cargar()
      setAviso('Venta anulada. Los insumos volvieron al stock ✓')
    } catch (err) {
      setAviso(motivoDe(err, 'No se pudo anular'))
    }
  }

  if (error) return <div className="screen"><h1>Ventas de hoy</h1><p className="error">No se pudieron cargar las ventas.</p></div>
  if (!ventas) return <div className="screen"><h1>Ventas de hoy</h1><p className="muted">Cargando…</p></div>

  const activas = ventas.filter((v) => v.estado === 'activa')
  const total = activas.reduce((s, v) => s + v.total, 0)

  return (
    <div className="screen">
      {aviso && <div className="toast" role="status">{aviso}</div>}
      <div className="header">
        <div>
          <h1>Ventas de hoy</h1>
        </div>
        <Volver to="/mas" />
      </div>

      <section className="card hero hoy">
        <div>
          <div className="hoy-linea">
            <h2>Total del día</h2>
            <span>{activas.length} {activas.length === 1 ? 'registro' : 'registros'}</span>
          </div>
          <div className="hero-num">{fmtSoles(total)}</div>
        </div>
      </section>

      {ventas.length === 0 && <p className="empty">Todavía no se registraron las ventas de hoy.</p>}

      <div className="ventas-grid">
      {ventas.map((v) => (
        <Tarjeta key={v.id} className={`venta ${v.estado === 'anulada' ? 'anulada' : ''}`}>
          <div className="pg-head">
            <div>
              {/* Las ventas se registran al cierre, por plato: sin forma de pago ni mesa. */}
              <div className="row-title">Registro de las {hora(v.fecha)}</div>
              <div className="muted small">{resumenItems(v.items)}</div>
            </div>
            <div style={{ textAlign: 'right' }}>
              <b>{fmtSoles(v.total)}</b>
            </div>
          </div>

          {v.estado === 'anulada' ? (
            <span className="pill critico" style={{ alignSelf: 'flex-start' }}>Anulada</span>
          ) : confirmar === v.id ? (
            <div className="actions">
              <BotonPrimario variante="ghost" className="small" onClick={() => setConfirmar(null)}>Cancelar</BotonPrimario>
              <BotonPrimario variante="danger" className="small" onClick={() => anular(v.id)}>Sí, anular</BotonPrimario>
            </div>
          ) : (
            <button className="link-btn" style={{ alignSelf: 'flex-start', marginLeft: -8 }} onClick={() => setConfirmar(v.id)}>Anular registro</button>
          )}
        </Tarjeta>
      ))}
      </div>
    </div>
  )
}
