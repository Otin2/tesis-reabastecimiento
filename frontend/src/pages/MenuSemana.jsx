import { useEffect, useState } from 'react'
import { api, motivoDe } from '../lib/api'
import { Tarjeta, BotonPrimario, Volver, useMedia } from '../components/ui'

const DIAS = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado']
const DIAS_CORTOS = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb']
const MESES = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre']
const GRUPOS = [['Entradas', 'Entrada'], ['Segundos', 'Segundo']]

const pad = (n) => String(n).padStart(2, '0')
const iso = (d) => `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
// Fechas 'YYYY-MM-DD' sin horas: se suman días al mediodía para que el cambio de hora no las mueva.
const sumarDias = (fecha, n) => {
  const d = new Date(`${fecha}T12:00:00`)
  d.setDate(d.getDate() + n)
  return iso(d)
}
// Lunes de la semana a planificar: el de esta semana, o el de la próxima si hoy es domingo.
const lunesInicial = () => {
  const d = new Date()
  d.setDate(d.getDate() + (d.getDay() === 0 ? 1 : 1 - d.getDay()))
  return iso(d)
}
const partes = (fecha) => ({ dia: Number(fecha.slice(8)), mes: Number(fecha.slice(5, 7)) - 1 })
const etiquetaSemana = (lunes) => {
  const a = partes(lunes)
  const b = partes(sumarDias(lunes, 5))
  return a.mes === b.mes ? `${a.dia} al ${b.dia} de ${MESES[a.mes]}` : `${a.dia} de ${MESES[a.mes]} al ${b.dia} de ${MESES[b.mes]}`
}
const igual = (a = [], b = []) => a.length === b.length && a.every((x) => b.includes(x))

// Menú de la semana: para cada día de lunes a sábado, qué entradas y qué segundos se ofrecen.
export default function MenuSemana() {
  const [lunes, setLunes] = useState(lunesInicial)
  const [data, setData] = useState(null)
  const [error, setError] = useState(false)
  const [guardado, setGuardado] = useState({}) // fecha -> plato_ids que ya están guardados
  const [borrador, setBorrador] = useState({}) // fecha -> plato_ids que se ven marcados
  const [ocupados, setOcupados] = useState([]) // fechas que se están guardando
  const [copiando, setCopiando] = useState(false)
  const [aviso, setAviso] = useState('')
  const calendario = useMedia('(min-width: 1024px)') // en pantallas anchas: un calendario de lunes a sábado

  useEffect(() => {
    let vigente = true
    setData(null)
    setError(false)
    api.menuPlanificado(lunes)
      .then((r) => {
        if (!vigente) return
        const ids = Object.fromEntries(r.dias.map((d) => [d.fecha, d.plato_ids]))
        setData(r)
        setGuardado(ids)
        setBorrador(ids)
      })
      .catch(() => vigente && setError(true))
    return () => { vigente = false }
  }, [lunes])

  useEffect(() => {
    if (!aviso) return
    const t = setTimeout(() => setAviso(''), 2400)
    return () => clearTimeout(t)
  }, [aviso])

  const sinGuardar = data ? data.dias.filter((d) => !igual(borrador[d.fecha], guardado[d.fecha])).map((d) => d.fecha) : []

  function cambiarSemana(n) {
    if (sinGuardar.length && !window.confirm('Hay días sin guardar. Si cambias de semana se pierden esos cambios. ¿Cambiar de semana?')) return
    setLunes(sumarDias(data?.desde ?? lunes, 7 * n))
  }

  const alternar = (fecha, id) =>
    setBorrador((b) => {
      const l = b[fecha] ?? []
      return { ...b, [fecha]: l.includes(id) ? l.filter((x) => x !== id) : [...l, id] }
    })

  async function guardar(fechas) {
    setOcupados((o) => [...o, ...fechas])
    const enviados = Object.fromEntries(fechas.map((f) => [f, borrador[f] ?? []]))
    const res = await Promise.allSettled(fechas.map((f) => api.guardarMenuDia(f, enviados[f])))
    setGuardado((g) => ({ ...g, ...Object.fromEntries(fechas.filter((_, i) => res[i].status === 'fulfilled').map((f) => [f, enviados[f]])) }))
    setOcupados((o) => o.filter((f) => !fechas.includes(f)))
    const fallo = res.find((r) => r.status === 'rejected')
    setAviso(fallo ? motivoDe(fallo.reason, 'No se pudo guardar. Intenta de nuevo.') : 'Guardado ✓')
  }

  // Trae el menú de la semana anterior y lo deja marcado; cada día se guarda después.
  async function copiarAnterior() {
    setCopiando(true)
    try {
      const prev = await api.menuPlanificado(sumarDias(data.desde, -7))
      if (prev.dias.every((d) => d.plato_ids.length === 0)) return setAviso('La semana anterior no tiene menú')
      setBorrador(Object.fromEntries(data.dias.map((d, k) => [d.fecha, [...(prev.dias[k]?.plato_ids ?? [])]])))
      setAviso('Copiado: revisa y toca Guardar')
    } catch (err) {
      setAviso(motivoDe(err, 'No se pudo copiar la semana anterior'))
    } finally {
      setCopiando(false)
    }
  }

  const titulo = (
    <div className="header">
      <div>
        <h1>Menú de la semana</h1>
        <p className="muted">Qué entradas y segundos hay cada día</p>
      </div>
      <Volver to="/mas" />
    </div>
  )

  if (error) return <div className="screen">{titulo}<p className="error">No se pudo cargar el menú de la semana.</p></div>
  if (!data) return <div className="screen">{titulo}<p className="muted">Cargando…</p></div>

  const hoy = iso(new Date())
  const nombre = Object.fromEntries(data.platos.map((p) => [p.id, p.nombre]))
  const grupos = [
    ...GRUPOS.map(([t, cat]) => [t, data.platos.filter((p) => p.categoria === cat)]),
    ['Otros', data.platos.filter((p) => !GRUPOS.some(([, cat]) => cat === p.categoria))],
  ].filter(([, lista]) => lista.length > 0)

  const cuentaDe = (fecha, cat) =>
    (borrador[fecha] ?? []).filter((id) => data.platos.find((p) => p.id === id)?.categoria === cat).length
  const navSemana = (
    <Tarjeta className="semana-nav">
      <button type="button" aria-label="Semana anterior" onClick={() => cambiarSemana(-1)}>‹</button>
      <span className="semana-txt" aria-live="polite">{etiquetaSemana(data.desde)}</span>
      <button type="button" aria-label="Semana siguiente" onClick={() => cambiarSemana(1)}>›</button>
    </Tarjeta>
  )

  if (calendario) {
    return (
      <div className="screen">
        {aviso && <div className="toast" role="status">{aviso}</div>}
        {titulo}

        <div className="semana-barra">
          {navSemana}
          <BotonPrimario variante="ghost" className="small" disabled={copiando} onClick={copiarAnterior}>
            {copiando ? 'Copiando…' : 'Copiar de la semana anterior'}
          </BotonPrimario>
          <span className="semana-espacio" />
          <BotonPrimario className="small" disabled={!sinGuardar.length || sinGuardar.some((f) => ocupados.includes(f))} onClick={() => guardar(sinGuardar)}>
            {sinGuardar.length > 1 ? `Guardar los ${sinGuardar.length} días` : sinGuardar.length ? 'Guardar el día con cambios' : 'Todo guardado'}
          </BotonPrimario>
        </div>

        <table className="semana-tabla">
          <caption className="sr-only">Platos de cada día, de lunes a sábado. Marca una casilla para ofrecer ese plato ese día.</caption>
          <colgroup>
            <col className="col-plato" />
            {data.dias.map((d) => <col key={d.fecha} className={d.fecha === hoy ? 'col-hoy' : ''} />)}
          </colgroup>
          <thead>
            <tr>
              <th scope="col" className="st-plato">Plato</th>
              {data.dias.map((d, k) => (
                <th key={d.fecha} scope="col" className={`st-dia${d.fecha === hoy ? ' es-hoy' : ''}`}>
                  <span className="sr-only">{DIAS[k]} </span>
                  <span className="st-dia-n" aria-hidden="true">{DIAS_CORTOS[k]}</span>
                  <span className="st-dia-num">{partes(d.fecha).dia}</span>
                  {d.fecha === hoy && <span className="st-hoy">Hoy</span>}
                </th>
              ))}
            </tr>
          </thead>
          {grupos.map(([t, lista]) => (
            <tbody key={t}>
              <tr className="st-grupo">
                <th scope="rowgroup" colSpan={data.dias.length + 1}>{t}</th>
              </tr>
              {lista.map((p) => (
                <tr key={p.id}>
                  <th scope="row" className="st-plato">{p.nombre}</th>
                  {data.dias.map((d, k) => {
                    const on = (borrador[d.fecha] ?? []).includes(p.id)
                    return (
                      <td key={d.fecha} className={d.fecha === hoy ? 'es-hoy' : ''}>
                        <button
                          type="button"
                          role="checkbox"
                          aria-checked={on}
                          aria-label={`${p.nombre}, ${DIAS[k]} ${partes(d.fecha).dia}`}
                          className={`st-celda${on ? ' on' : ''}`}
                          onClick={() => alternar(d.fecha, p.id)}
                        >
                          {on && (
                            <svg viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="3" strokeLinecap="round" strokeLinejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5" /></svg>
                          )}
                        </button>
                      </td>
                    )
                  })}
                </tr>
              ))}
            </tbody>
          ))}
          <tfoot>
            <tr>
              <th scope="row" className="st-plato">Elegidos<span className="st-ayuda">entradas + segundos</span></th>
              {data.dias.map((d) => {
                const cambios = sinGuardar.includes(d.fecha)
                const n = (borrador[d.fecha] ?? []).length
                return (
                  <td key={d.fecha} className={d.fecha === hoy ? 'es-hoy' : ''}>
                    <span className="st-cuenta">{cuentaDe(d.fecha, 'Entrada')} + {cuentaDe(d.fecha, 'Segundo')}</span>
                    <span className={`st-estado${cambios ? ' pendiente' : ''}`}>{cambios ? 'Sin guardar' : n ? 'Guardado' : 'Sin menú'}</span>
                    <BotonPrimario className="small st-guardar" disabled={!cambios || ocupados.includes(d.fecha)} onClick={() => guardar([d.fecha])}>
                      {ocupados.includes(d.fecha) ? 'Guardando…' : 'Guardar'}
                    </BotonPrimario>
                  </td>
                )
              })}
            </tr>
          </tfoot>
        </table>
        <p className="muted small">Cada día se guarda por separado: marca los platos y toca Guardar debajo de ese día.</p>
      </div>
    )
  }

  return (
    <div className="screen">
      {aviso && <div className="toast" role="status">{aviso}</div>}
      {titulo}

      {navSemana}
      <BotonPrimario variante="ghost" className="small" disabled={copiando} onClick={copiarAnterior} style={{ alignSelf: 'flex-start' }}>
        {copiando ? 'Copiando…' : 'Copiar de la semana anterior'}
      </BotonPrimario>

      {data.dias.map((d, k) => {
        const marcados = borrador[d.fecha] ?? []
        const cambios = sinGuardar.includes(d.fecha)
        const cuenta = (cat) => marcados.filter((id) => data.platos.find((p) => p.id === id)?.categoria === cat).length
        const { dia } = partes(d.fecha)
        return (
          <Tarjeta key={d.fecha} className="dia-card">
            <div className="dia-cab">
              <h2>{DIAS[k]} {dia}</h2>
              {d.fecha === hoy && <span className="pill ok">Hoy</span>}
            </div>
            {grupos.map(([t, lista]) => (
              <div key={t} className="dia-grupo">
                <div className="dia-grupo-t">{t} · {t === 'Otros' ? lista.filter((p) => marcados.includes(p.id)).length : cuenta(GRUPOS.find(([g]) => g === t)[1])} elegidas</div>
                <div className="chips-plato">
                  {lista.map((p) => {
                    const on = marcados.includes(p.id)
                    return (
                      <button key={p.id} type="button" role="checkbox" aria-checked={on} className={`chip-plato ${on ? 'on' : ''}`} onClick={() => alternar(d.fecha, p.id)}>
                        {on && <span aria-hidden>✓ </span>}{nombre[p.id]}
                      </button>
                    )
                  })}
                </div>
              </div>
            ))}
            <div className="dia-pie">
              <span className="muted small">{cambios ? 'Cambios sin guardar' : marcados.length ? 'Guardado ✓' : 'Sin menú'}</span>
              <BotonPrimario className="small" disabled={!cambios || ocupados.includes(d.fecha)} onClick={() => guardar([d.fecha])}>
                {ocupados.includes(d.fecha) ? 'Guardando…' : 'Guardar día'}
              </BotonPrimario>
            </div>
          </Tarjeta>
        )
      })}

      {sinGuardar.length > 1 && (
        <BotonPrimario disabled={sinGuardar.some((f) => ocupados.includes(f))} onClick={() => guardar(sinGuardar)}>
          Guardar los {sinGuardar.length} días con cambios
        </BotonPrimario>
      )}
    </div>
  )
}
