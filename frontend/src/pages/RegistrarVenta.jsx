import { useEffect, useMemo, useState } from 'react'
import { api, fmtSoles, motivoDe } from '../lib/api'
import { Tarjeta, BotonPrimario } from '../components/ui'

// [texto del filtro, categoría del plato]. Cada menú lleva una entrada y un segundo.
const FILTROS = [['Todos', null], ['Entradas', 'Entrada'], ['Segundos', 'Segundo']]

export default function RegistrarVenta() {
  const [platos, setPlatos] = useState([])
  const [cant, setCant] = useState({})
  const [busca, setBusca] = useState('')
  const [cat, setCat] = useState(null)
  const [guardando, setGuardando] = useState(false)
  const [aviso, setAviso] = useState('')
  const [ultima, setUltima] = useState(null) // última venta guardada, para poder deshacerla

  useEffect(() => {
    api.platos().then(setPlatos).catch(() => setAviso('No se pudieron cargar los platos'))
  }, [])

  useEffect(() => {
    if (!aviso) return
    const t = setTimeout(() => { setAviso(''); setUltima(null) }, ultima ? 8000 : 2400)
    return () => clearTimeout(t)
  }, [aviso, ultima])

  const visibles = useMemo(
    () =>
      platos.filter(
        (p) =>
          (cat === null || p.categoria === cat) &&
          p.nombre.toLowerCase().includes(busca.toLowerCase()),
      ),
    [platos, cat, busca],
  )

  const fijar = (id, valor) =>
    setCant((c) => {
      const n = Math.max(0, parseInt(valor, 10) || 0)
      const { [id]: _, ...resto } = c
      return n ? { ...resto, [id]: n } : resto
    })

  const cambiar = (id, d) =>
    setCant((c) => {
      const n = Math.max(0, (c[id] || 0) + d)
      const { [id]: _, ...resto } = c
      return n ? { ...resto, [id]: n } : resto
    })

  // Un menú = un segundo (S/ 14); las entradas van incluidas y no suman al total.
  const unidades = Object.values(cant).reduce((s, n) => s + n, 0)
  const menus = platos.reduce((s, p) => s + (p.precio > 0 ? cant[p.id] || 0 : 0), 0)
  const entradas = unidades - menus
  const total = platos.reduce((s, p) => s + (cant[p.id] || 0) * p.precio, 0)
  const elegidos = platos.filter((p) => cant[p.id])

  async function guardar() {
    setGuardando(true)
    try {
      const items = Object.entries(cant).map(([id, cantidad]) => ({ plato_id: Number(id), cantidad }))
      // Registro del día por plato: la forma de pago no se usa (la API conserva sus valores por defecto).
      const r = await api.guardarVenta({ items, metodo_pago: 'efectivo', tipo: 'mesa', mesa: '' })
      setUltima({ id: r.id, cant })
      setCant({})
      setAviso('Ventas del día guardadas ✓')
    } catch (err) {
      setUltima(null)
      setAviso(motivoDe(err, 'No se pudo guardar. Intenta de nuevo.'))
    } finally {
      setGuardando(false)
    }
  }

  async function deshacer() {
    const u = ultima
    setUltima(null)
    try {
      await api.anularVenta(u.id, 'Deshecha al momento')
      setCant(u.cant)
      setAviso('Registro deshecho: corrígelo y vuelve a guardar')
    } catch (err) {
      setAviso(motivoDe(err, 'No se pudo deshacer'))
    }
  }

  return (
    <>
      {aviso && (
        <div className="toast sobre-barra" role="status">
          {aviso}
          {ultima && <button className="toast-btn" onClick={deshacer}>Deshacer</button>}
        </div>
      )}
      <div className="screen con-barra">
        <div className="header">
          <div>
            <h1>Ventas del día</h1>
            <p className="muted small">Al cierre, escribe cuántas entradas y cuántos segundos vendiste de cada uno.</p>
          </div>
        </div>

        <div className="venta-cuerpo">
          <div className="venta-platos">
            <div className="barra-filtros">
              <input className="input" type="search" placeholder="Buscar plato…" aria-label="Buscar plato" value={busca} onChange={(e) => setBusca(e.target.value)} />
              <div className="filters" role="group" aria-label="Mostrar">
                {FILTROS.map(([texto, c]) => (
                  <button key={texto} className={`pill chip ${cat === c ? 'active' : ''}`} aria-pressed={cat === c} onClick={() => setCat(c)}>{texto}</button>
                ))}
              </div>
            </div>

            <div className="grid platos-venta">
              {visibles.map((p) => (
                <Tarjeta key={p.id} className={`plato ${cant[p.id] ? 'sel' : ''}`}>
                  <div>
                    <div className="plato-name">{p.nombre}</div>
                    <div className="plato-price">{p.precio > 0 ? fmtSoles(p.precio) : 'Incluida en el menú'}</div>
                  </div>
                  <div className="stepper">
                    <button aria-label={`Quitar ${p.nombre}`} onClick={() => cambiar(p.id, -1)}>−</button>
                    <input className="cantidad" inputMode="numeric" aria-label={`Cantidad de ${p.nombre}`} value={cant[p.id] || ''} placeholder="0" onChange={(e) => fijar(p.id, e.target.value)} />
                    <button className="plus" aria-label={`Agregar ${p.nombre}`} onClick={() => cambiar(p.id, 1)}>+</button>
                  </div>
                </Tarjeta>
              ))}
            </div>
            {visibles.length === 0 && platos.length > 0 && <p className="empty">No hay platos con ese nombre.</p>}
          </div>

          {/* En el celular es la barra fija de abajo; en escritorio, el resumen fijo a la derecha. */}
          <div className="savebar venta-resumen">
            <h2 className="resumen-t">Resumen</h2>
            {elegidos.length > 0 ? (
              <ul className="resumen-lineas">
                {elegidos.map((p) => (
                  <li key={p.id}>
                    <span><b>{cant[p.id]}</b> {p.nombre}</span>
                    <span className="muted">{p.precio > 0 ? fmtSoles(cant[p.id] * p.precio) : 'incluida'}</span>
                  </li>
                ))}
              </ul>
            ) : (
              <p className="resumen-lineas muted small">Todavía no marcas platos. Usa + o escribe la cantidad.</p>
            )}
            <div className="total">
              <span className="muted small">
                {menus} {menus === 1 ? 'menú' : 'menús'}{entradas > 0 && ` · ${entradas} ${entradas === 1 ? 'entrada' : 'entradas'}`}
              </span>
              <strong>{fmtSoles(total)}</strong>
            </div>
            <BotonPrimario disabled={!unidades || guardando} onClick={guardar}>
              {guardando ? 'Guardando…' : 'Guardar ventas del día'}
            </BotonPrimario>
          </div>
        </div>
      </div>
    </>
  )
}
