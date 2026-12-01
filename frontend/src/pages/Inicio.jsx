import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { api, fmtCantidad, fmtDias, fmtSoles } from '../lib/api'
import { useAjustes } from '../lib/ajustes'
import { Tarjeta, Pill, BotonPrimario, BotonEnlace, Medidor, Icons } from '../components/ui'

const ACCESOS = [
  ['/lista', Icons.lista, 'Lista de compras', 'Qué comprar y registrar lo comprado'],
  ['/menu-semana', Icons.calendario, 'Menú de la semana', 'Entradas y segundos de cada día'],
  ['/insumos', Icons.insumos, 'Insumos y stock', 'Contar stock, mermas e importar'],
  ['/ganancias', Icons.ganancias, 'Ganancias', 'Cuánto queda después de gastos'],
]

const saludo = () => {
  const h = new Date().getHours()
  return h < 12 ? 'Buenos días' : h < 19 ? 'Buenas tardes' : 'Buenas noches'
}
export default function Inicio() {
  const { ajustes } = useAjustes()
  const [data, setData] = useState(null)
  const [ventas, setVentas] = useState([])
  const [costoLista, setCostoLista] = useState(null)
  const [error, setError] = useState(false)

  const cargar = () => {
    setError(false)
    api.resumen().then(setData).catch(() => setError(true))
    // Detalle del día y costo de reponer: si fallan, Inicio se muestra igual sin ellos.
    api.ventasHoy().then((v) => setVentas(v.filter((x) => x.estado === 'activa'))).catch(() => setVentas([]))
    api.listaCompras().then((l) => setCostoLista(l.costo_total)).catch(() => setCostoLista(null))
  }
  useEffect(cargar, [])

  const alertas = data?.por_agotarse ?? []
  const porVencer = data?.por_vencer ?? []


  return (
    <div className="screen inicio">
      <div className="header">
        <div>
          <h1>{saludo()}</h1>
          <p className="muted">{ajustes.restaurante ? `${ajustes.restaurante} · ` : ''}{new Date().toLocaleDateString('es-PE', { weekday: 'long', day: 'numeric', month: 'long' })}</p>
        </div>
        <Link to="/ajustes" className="icon-btn solo-movil" aria-label="Ajustes">{Icons.ajustes}</Link>
      </div>

      {error && (
        <>
          <p className="error">No se pudo cargar el resumen.</p>
          <BotonPrimario variante="ghost" className="small" style={{ alignSelf: 'flex-start' }} onClick={cargar}>Reintentar</BotonPrimario>
        </>
      )}

      <div className="inicio-grid">
        <div className="inicio-col">
          {/* El día de hoy: cuánto va vendido, a qué hora y cómo se cobró */}
          <section className="card hero hoy inicio-hoy">
            <Link to="/ventas" className="hoy-top">
              <div className="hoy-linea">
                <span>Vendido hoy</span>
                <span>ver ventas ›</span>
              </div>
              <div className="hero-num">{data ? fmtSoles(data.total) : '–'}</div>
              <p>
                {!data ? ' ' : data.platos === 0 ? 'Todavía no hay ventas hoy' : (
                  `${data.platos} ${data.platos === 1 ? 'plato vendido' : 'platos vendidos'}`
                )}
              </p>
            </Link>

            <BotonEnlace to="/vender" className="big hoy-cta">Registrar ventas del día</BotonEnlace>
          </section>

          {/* Accesos rápidos: solo en pantallas anchas (en el celular está la barra de abajo y "Más") */}
          <section className="card inicio-accesos" aria-labelledby="accesos-t">
            <h2 id="accesos-t">Accesos rápidos</h2>
            <div className="accesos">
              {ACCESOS.map(([to, ic, titulo, sub]) => (
                <Link key={to} to={to} className="acceso">
                  <span className="enlace-ic">{ic}</span>
                  <span className="enlace-txt">
                    <span className="row-title">{titulo}</span>
                    <span className="muted small">{sub}</span>
                  </span>
                </Link>
              ))}
            </div>
          </section>

          {/* Entrada al asistente con forma de caja de mensaje */}
          <Link to="/asistente" className="pregunta">
            <span>Dile al asistente «vendí 12 polladas»</span>
            <span className="send" aria-hidden="true">{Icons.enviar}</span>
          </Link>
        </div>
        <div className="inicio-col">
          {/* Qué falta y cuánto cuesta reponerlo */}
          <Tarjeta className="inicio-compras">
            <div className="sec-head">
              <h2>{ajustes.alertas ? 'Para comprar' : 'Compras'}</h2>
              {ajustes.alertas && alertas.length > 0 && (
                <span className="muted small">{alertas.length} {alertas.length === 1 ? 'insumo bajo' : 'insumos bajos'}</span>
              )}
            </div>
            {ajustes.alertas && data && alertas.length === 0 && <p className="muted">Todo en orden, no hay insumos bajos.</p>}
            {ajustes.alertas && alertas.map((i) => (
                <Link key={i.id} to="/insumos" state={{ abrir: i.id }} className="stock-row">
                  <div className="stock-top">
                    <span className="row-title">{i.nombre}</span>
                    <Pill nivel={i.nivel} />
                  </div>
                  <Medidor stock={i.stock} punto={i.punto_reorden} nivel={i.nivel} />
                  <div className="muted small">
                    Quedan {fmtCantidad(i.stock, i.unidad)}
                    {i.dias_restantes != null && <> · <strong>alcanza {fmtDias(i.dias_restantes)}</strong></>}
                    {' '}· avisa en {fmtCantidad(i.punto_reorden, i.unidad)}
                  </div>
                </Link>
            ))}
            {alertas.length > 0 && (
              <div className="reponer">
                {costoLista != null && (
                  <p>Reponer todo cuesta aprox. <strong>{fmtSoles(costoLista)}</strong></p>
                )}
                <BotonEnlace to="/lista" variante="secondary">Ver lista de compras</BotonEnlace>
              </div>
            )}
          </Tarjeta>

          {porVencer.length > 0 && (
            <Tarjeta className="inicio-vencer">
              <h2 style={{ marginBottom: 6 }}>Por vencer</h2>
              {porVencer.map((i) => (
                <Link key={i.insumo_id} to="/insumos" state={{ abrir: i.insumo_id }} className="alert-row alert-link">
                  <div>
                    <div className="row-title">{i.nombre}</div>
                    <div className="muted small">Quedan {fmtCantidad(i.stock, i.unidad)} · toca para revisar</div>
                  </div>
                  <Pill nivel={i.dias_restantes <= 0 ? 'Crítico' : 'Bajo'} texto={i.estado} />
                </Link>
              ))}
            </Tarjeta>
          )}

        </div>
      </div>
    </div>
  )
}
