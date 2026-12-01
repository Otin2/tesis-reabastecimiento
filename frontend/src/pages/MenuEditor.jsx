import { useEffect, useMemo, useState } from 'react'
import { useNavigate, useParams } from 'react-router-dom'
import { api, fmtSoles, num, motivoDe } from '../lib/api'
import { Tarjeta, BotonPrimario, Volver } from '../components/ui'

const CATEGORIAS = ['Entrada', 'Segundo']
const PRECIO_MENU = '14'

// Crear o editar un plato con su receta (cuánto lleva de cada insumo).
export default function MenuEditor() {
  const { id } = useParams()
  const navigate = useNavigate()
  const nuevo = id === 'nuevo'

  const [catalogo, setCatalogo] = useState(null)
  const [cargado, setCargado] = useState(nuevo)
  const [nombre, setNombre] = useState('')
  const [categoria, setCategoria] = useState('Segundo')
  const [legado, setLegado] = useState('') // categoría antigua (Menú, Carta, Bebidas) de un plato ya creado: se sigue mostrando
  const [precio, setPrecio] = useState(nuevo ? PRECIO_MENU : '')
  const [activo, setActivo] = useState(true)
  const [receta, setReceta] = useState([]) // [{ insumo_id, cantidad: '120' }]
  const [elegido, setElegido] = useState('')
  const [ocupado, setOcupado] = useState(false)
  const [error, setError] = useState('')

  useEffect(() => {
    api.insumos().then((l) => setCatalogo(l.filter((i) => i.en_recetas))).catch(() => setError('No se pudieron cargar los insumos.'))
    if (!nuevo) {
      api.platosAdmin()
        .then((ps) => {
          const p = ps.find((x) => String(x.id) === id)
          if (!p) return setError('No se encontró el plato.')
          setNombre(p.nombre)
          setCategoria(p.categoria)
          if (!CATEGORIAS.includes(p.categoria)) setLegado(p.categoria)
          setPrecio(String(p.precio))
          setActivo(p.activo)
          setReceta(p.receta.map((r) => ({ insumo_id: r.insumo_id, cantidad: String(r.cantidad) })))
          setCargado(true)
        })
        .catch(() => setError('No se pudo cargar el plato.'))
    }
  }, [id, nuevo])

  const porId = useMemo(() => Object.fromEntries((catalogo ?? []).map((i) => [i.id, i])), [catalogo])
  const disponibles = (catalogo ?? []).filter((i) => !receta.some((r) => r.insumo_id === i.id))

  // Vista previa mientras se edita; al guardar, el costo oficial lo calcula el sistema.
  const costo = receta.reduce((s, r) => s + (num(r.cantidad) || 0) * (porId[r.insumo_id]?.costo_unitario ?? 0), 0)
  const p = num(precio) || 0
  const ganancia = p - costo
  const margen = p > 0 ? (ganancia / p) * 100 : 0

  // Las entradas van incluidas en el menú: su precio puede ser 0.
  const entrada = categoria === 'Entrada'
  const valido = nombre.trim() && (entrada ? p >= 0 : p > 0) && receta.every((r) => num(r.cantidad) > 0)
  const categorias = legado ? [...CATEGORIAS, legado] : CATEGORIAS

  function elegirCategoria(c) {
    setCategoria(c)
    // Sugerencia al crear: la entrada va incluida (S/ 0) y el segundo cuesta lo que el menú.
    if (nuevo) setPrecio(c === 'Entrada' ? '0' : c === 'Segundo' ? PRECIO_MENU : precio)
  }

  function agregar() {
    if (!elegido) return
    setReceta((r) => [...r, { insumo_id: Number(elegido), cantidad: '' }])
    setElegido('')
  }

  async function guardar() {
    setOcupado(true)
    setError('')
    try {
      await api.guardarPlato({
        id: nuevo ? undefined : Number(id),
        nombre: nombre.trim(),
        categoria,
        precio: p,
        activo,
        receta: receta.map((r) => ({ insumo_id: r.insumo_id, cantidad: num(r.cantidad) })),
      })
      navigate('/menu', { state: { aviso: nuevo ? 'Plato creado ✓' : 'Cambios guardados ✓' } })
    } catch (err) {
      setError(motivoDe(err, 'No se pudo guardar. Intenta de nuevo.'))
      setOcupado(false)
    }
  }

  if (!cargado || !catalogo) {
    return <div className="screen"><h1>{nuevo ? 'Nuevo plato' : 'Editar plato'}</h1>{error ? <p className="error">{error}</p> : <p className="muted">Cargando…</p>}</div>
  }

  return (
    <>
      <div className="screen con-barra media">
        <div className="header">
          <h1>{nuevo ? 'Nuevo plato' : 'Editar plato'}</h1>
          <Volver to="/menu" />
        </div>

        <div className="editor-grid">
        <div className="ed-col">
        <Tarjeta style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div className="field">
            <label htmlFor="p-nombre">Nombre</label>
            <input id="p-nombre" className="input" value={nombre} onChange={(e) => setNombre(e.target.value)} />
          </div>
          <div className={`segmentos ${categorias.length === 2 ? 'dos' : ''}`} role="radiogroup" aria-label="Categoría">
            {categorias.map((c) => (
              <button key={c} type="button" role="radio" aria-checked={categoria === c} className={categoria === c ? 'on' : ''} onClick={() => elegirCategoria(c)}>{c}</button>
            ))}
          </div>
          <div className="field">
            <label htmlFor="p-precio">Precio de venta (S/)</label>
            <input id="p-precio" className="input" inputMode="decimal" value={precio} onChange={(e) => setPrecio(e.target.value)} />
            {entrada && <span className="muted small">Las entradas van incluidas en el menú: déjala en 0.</span>}
          </div>
          <label className="ajuste-fila">
            <span>Activo hoy<span className="muted small" style={{ display: 'block' }}>Si lo apagas, no sale al vender</span></span>
            <input type="checkbox" role="switch" className="switch" checked={activo} onChange={(e) => setActivo(e.target.checked)} />
          </label>
        </Tarjeta>
        </div>

        <div className="ed-col">
        <h2>Receta</h2>
        <p className="muted small" style={{ marginTop: -6 }}>Cuánto lleva UN plato de cada insumo. Con esto se descuenta el stock al vender.</p>

        {receta.map((r) => {
          const i = porId[r.insumo_id]
          return (
            <Tarjeta key={r.insumo_id} className="receta-fila">
              <span className="row-title">{i?.nombre}</span>
              <input className="input" inputMode="decimal" aria-label={`Cantidad de ${i?.nombre}`} value={r.cantidad} placeholder="0"
                onChange={(e) => setReceta((rs) => rs.map((x) => (x.insumo_id === r.insumo_id ? { ...x, cantidad: e.target.value } : x)))} />
              <span className="muted">{i?.unidad}</span>
              <button type="button" className="quitar" aria-label={`Quitar ${i?.nombre}`} onClick={() => setReceta((rs) => rs.filter((x) => x.insumo_id !== r.insumo_id))}>✕</button>
            </Tarjeta>
          )
        })}
        {receta.length === 0 && <p className="muted small">Este plato aún no lleva insumos: no descontará stock.</p>}

        <Tarjeta>
          <div className="extra-fila">
            <select className="input" aria-label="Agregar insumo a la receta" value={elegido} onChange={(e) => setElegido(e.target.value)} style={{ flex: 1, width: 'auto' }}>
              <option value="">Elegir insumo…</option>
              {disponibles.map((i) => <option key={i.id} value={i.id}>{i.nombre}</option>)}
            </select>
            <BotonPrimario variante="secondary" className="small" disabled={!elegido} onClick={agregar}>Agregar</BotonPrimario>
          </div>
          {catalogo.length === 0 && <p className="muted small" style={{ marginTop: 8 }}>Primero crea insumos en Más → Insumos.</p>}
        </Tarjeta>
        </div>
        </div>

        {error && <p className="error" role="alert">{error}</p>}

        <div className="savebar">
          <div className="total">
            <span className="muted small">{p > 0 ? `Costo ${fmtSoles(costo)} · ganas ${fmtSoles(ganancia)}` : `Costo ${fmtSoles(costo)} por entrada`}</span>
            <strong>{p > 0 ? `${margen.toFixed(1)} % de margen` : 'Incluida en el menú'}</strong>
          </div>
          <BotonPrimario disabled={!valido || ocupado} onClick={guardar}>{ocupado ? 'Guardando…' : 'Guardar'}</BotonPrimario>
        </div>
      </div>
    </>
  )
}
