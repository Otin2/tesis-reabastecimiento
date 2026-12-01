import { useEffect, useRef, useState } from 'react'
import { api, motivoDe } from '../lib/api'
import { Volver } from '../components/ui'
import '../styles/memoria.css'

// Memoria del negocio: notas del dueño y fichas de insumos y platos, buscables con palabras, por significado o de forma híbrida.
// Por defecto se busca por significado: en la evaluación con los datos del caso acertó primero 0.96 de las veces (híbrida 0.61, palabras 0.35).

const EJEMPLOS = ['¿Qué me dijo el pollero?', '¿Cómo guardo el culantro?', '¿Qué pasó cuando llovió?', '¿Qué anoté de Makro?']

const MODOS = [
  { id: 'palabras', nombre: 'Palabras clave', corto: 'Palabras', hace: 'Busca las mismas palabras que escribiste.' },
  { id: 'vectorial', nombre: 'Por significado', corto: 'Significado', hace: 'Entiende la idea aunque uses otras palabras.', recomendada: true },
  { id: 'hibrida', nombre: 'Híbrida', corto: 'Híbrida', hace: 'Combina las dos; con estas notas la mezcla con palabras le resta precisión.' },
]
const NOMBRE_MODO = Object.fromEntries(MODOS.map((m) => [m.id, m.nombre]))

const TIPOS = { nota: 'Nota', insumo: 'Insumo', plato: 'Plato' }
const FILTROS = [['todo', 'Todo'], ['nota', 'Notas'], ['insumo', 'Insumos'], ['plato', 'Platos']]
const MESES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'set', 'oct', 'nov', 'dic']
const POR_PAGINA = 8

const norm = (t) => String(t).normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase()
const VACIAS = new Set('que me el la los las lo le de del en y o a al con por para un una es se si mi mis su como cuando donde cual hay ya no mas pero sobre esto eso este esta'.split(' '))

// Raíces de las palabras de la pregunta, para marcar en el texto lo que coincide tal cual.
const raicesDe = (q) =>
  norm(q).replace(/[^a-z0-9ñ ]/g, ' ').split(/\s+/)
    .filter((p) => p.length > 2 && !VACIAS.has(p))
    .map((p) => (p.length > 4 ? p.slice(0, Math.max(4, p.length - 2)) : p))

function Resaltado({ texto, raices }) {
  if (!raices?.length) return texto
  return String(texto).split(/(\s+|[.,:;!?¿¡()"“”])/).map((parte, i) => {
    const n = norm(parte)
    return n.length > 2 && raices.some((r) => n.startsWith(r)) ? <mark key={i}>{parte}</mark> : parte
  })
}

function fmtFecha(iso) {
  if (!iso) return ''
  const d = new Date(iso)
  if (Number.isNaN(d.getTime())) return ''
  const hoy = new Date()
  const dias = Math.round((new Date(hoy.toDateString()) - new Date(d.toDateString())) / 86400000)
  if (dias <= 0) return 'Hoy'
  if (dias === 1) return 'Ayer'
  if (dias < 7) return `Hace ${dias} días`
  return `${d.getDate()} ${MESES[d.getMonth()]}${d.getFullYear() !== hoy.getFullYear() ? ` ${d.getFullYear()}` : ''}`
}

const fmtPuntaje = (p) => (typeof p === 'number' ? p.toFixed(p < 0.1 ? 4 : 2) : '')

const Chip = ({ tipo }) => <span className={`mem-tipo t-${tipo}`}>{TIPOS[tipo] ?? tipo}</span>

// Ícono de flecha dibujado (no un carácter).
const Flecha = ({ className = '' }) => (
  <svg className={`mem-flecha ${className}`} viewBox="0 0 40 16" aria-hidden="true" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">
    <path d="M2 8h34" /><path d="M30 2l6 6-6 6" />
  </svg>
)

// ---------- Resultado ----------
function Resultado({ r, max, raices, faltaEn = [], compacto = false }) {
  const pct = max > 0 && typeof r.puntaje === 'number' ? Math.max(4, (r.puntaje / max) * 100) : 0
  const unico = faltaEn.length === 2
  return (
    <li className={`mem-res${compacto ? ' compacto' : ''}${unico ? ' unico' : faltaEn.length ? ' distinto' : ''}`}>
      <div className="mem-res-cab">
        <Chip tipo={r.tipo} />
        <span className="mem-fecha">{fmtFecha(r.creado_at)}</span>
      </div>
      <h3 className="mem-res-titulo">{r.titulo}</h3>
      <p className="mem-res-texto"><Resaltado texto={r.texto} raices={raices} /></p>
      {faltaEn.length > 0 && (
        <p className="mem-falta">
          {unico ? 'Solo lo encontró este modo' : `No salió en ${NOMBRE_MODO[faltaEn[0]]}`}
        </p>
      )}
      <div className="mem-puntaje">
        <span className="mem-barra" aria-hidden="true"><i style={{ width: `${pct}%` }} /></span>
        <span className="mem-num"><span className="sr-only">Puntaje </span>{fmtPuntaje(r.puntaje)}</span>
      </div>
    </li>
  )
}

const Cargando = ({ n = 3 }) => (
  <ul className="mem-lista" aria-hidden="true">
    {Array.from({ length: n }, (_, i) => <li key={i} className="mem-res esqueleto"><i /><i /><i /></li>)}
  </ul>
)

function Vacio({ texto = 'No encontré nada parecido.', detalle }) {
  return (
    <div className="mem-vacio">
      <p className="row-title">{texto}</p>
      {detalle && <p className="muted small">{detalle}</p>}
    </div>
  )
}

function Fallo({ err, onReintentar }) {
  return (
    <div className="mem-fallo" role="alert">
      <p>{motivoDe(err, 'No pude buscar en la memoria. Revisa tu conexión e inténtalo otra vez.')}</p>
      <button type="button" className="btn small ghost" onClick={onReintentar}>Reintentar</button>
    </div>
  )
}

// ---------- Comparar los tres modos ----------
function Comparar({ data, raices }) {
  const ids = Object.fromEntries(MODOS.map((m) => [m.id, new Set((data[m.id]?.resultados ?? []).map((r) => String(r.id)))]))
  return (
    <div className="mem-comparar">
      {MODOS.map((m) => {
        const col = data[m.id] ?? { resultados: [] }
        const lista = col.resultados ?? []
        const max = Math.max(0, ...lista.map((r) => r.puntaje ?? 0))
        return (
          <section key={m.id} className={`mem-col ${m.id}${m.recomendada ? ' reco' : ''}`} aria-labelledby={`col-${m.id}`}>
            <header className="mem-col-cab">
              <div className="mem-col-fila">
                <h3 id={`col-${m.id}`}>
                  <span className={`mem-punto ${m.id}`} aria-hidden="true" />{m.nombre}
                  {m.recomendada && <span className="pill ok">Recomendada</span>}
                </h3>
                {typeof col.ms === 'number' && <span className="mem-ms">{col.ms} ms</span>}
              </div>
              <p className="mem-col-hace">{m.hace}</p>
            </header>
            {lista.length ? (
              <ol className="mem-lista">
                {lista.map((r) => (
                  <Resultado
                    key={r.id}
                    r={r}
                    max={max}
                    raices={raices}
                    compacto
                    faltaEn={MODOS.filter((o) => o.id !== m.id && !ids[o.id].has(String(r.id))).map((o) => o.id)}
                  />
                ))}
              </ol>
            ) : (
              <Vacio detalle={m.id === 'palabras' ? 'Ninguna nota usa esas mismas palabras.' : m.id === 'vectorial' ? 'Nada habla de esa idea.' : undefined} />
            )}
          </section>
        )
      })}
    </div>
  )
}

// ---------- Lo que el negocio recuerda ----------
function Recuerda({ version, onCambio }) {
  const [data, setData] = useState(null)
  const [error, setError] = useState(null)
  const [filtro, setFiltro] = useState('todo')
  const [todos, setTodos] = useState(false)
  const [anotando, setAnotando] = useState(false)
  const [nota, setNota] = useState('')
  const [guardando, setGuardando] = useState(false)
  const [errNota, setErrNota] = useState('')
  const [indexando, setIndexando] = useState(false)
  const [aviso, setAviso] = useState('')
  const notaRef = useRef(null)

  function cargar() {
    setError(null)
    return api.memoriaDocumentos().then(setData).catch((e) => setError(e))
  }
  useEffect(() => { cargar() }, [version])
  useEffect(() => { if (anotando) notaRef.current?.focus() }, [anotando])

  async function guardar(e) {
    e.preventDefault()
    if (!nota.trim()) return
    setGuardando(true)
    setErrNota('')
    try {
      await api.memoriaAnotar(nota.trim())
      setNota('')
      setAnotando(false)
      setFiltro('todo')
      setAviso('Listo, lo anoté. Ya puedes buscarlo.')
      onCambio() // vuelve a traer la lista y a buscar
    } catch (err) {
      setErrNota(motivoDe(err, 'No pude guardar la nota. Inténtalo otra vez.'))
    } finally {
      setGuardando(false)
    }
  }

  async function reindexar() {
    setIndexando(true)
    setAviso('')
    try {
      const r = await api.memoriaReindexar()
      setAviso(`Listo: ${r.total} cosas al día.`)
      onCambio()
    } catch (err) {
      setAviso(motivoDe(err, 'No pude volver a indexar. Inténtalo en un rato.'))
    } finally {
      setIndexando(false)
    }
  }

  const docs = data ? data.documentos.filter((d) => filtro === 'todo' || d.tipo === filtro) : []
  const visibles = todos ? docs : docs.slice(0, POR_PAGINA)
  const cuenta = (id) => (id === 'todo' ? data?.total : data?.por_tipo?.[id]) ?? 0

  return (
    <section className="mem-recuerda" aria-labelledby="mem-recuerda-t">
      <div className="mem-rec-cab">
        <h2 id="mem-recuerda-t">Lo que el negocio recuerda</h2>
        {data && <p className="muted small">{data.total} cosas guardadas: tus notas y una ficha por cada insumo y plato.</p>}
      </div>

      <div className="mem-rec-acciones">
        <button type="button" className="btn secondary small" onClick={() => setAnotando((a) => !a)} aria-expanded={anotando}>
          Anotar algo
        </button>
        <button type="button" className="btn ghost small" onClick={reindexar} disabled={indexando}>
          {indexando ? 'Indexando…' : 'Volver a indexar'}
        </button>
      </div>
      <p className="mem-aviso" aria-live="polite">{aviso}</p>

      {anotando && (
        <form className="mem-nota-form" onSubmit={guardar}>
          <label htmlFor="mem-nota">¿Qué quieres que recuerde?</label>
          <textarea
            id="mem-nota"
            ref={notaRef}
            className="input"
            rows={3}
            value={nota}
            onChange={(e) => setNota(e.target.value)}
            placeholder="Por ejemplo: el gasero viene los jueves; avisarle el miércoles."
          />
          {errNota && <p className="error" role="alert">{errNota}</p>}
          <div className="mem-nota-btns">
            <button type="button" className="btn ghost small" onClick={() => { setAnotando(false); setErrNota('') }}>Cancelar</button>
            <button type="submit" className="btn small" disabled={guardando || !nota.trim()}>{guardando ? 'Guardando…' : 'Guardar nota'}</button>
          </div>
        </form>
      )}

      <div className="segmentos cuatro mem-filtros" role="group" aria-label="Mostrar">
        {FILTROS.map(([id, txt]) => (
          <button
            key={id}
            type="button"
            className={filtro === id ? 'on' : ''}
            aria-pressed={filtro === id}
            onClick={() => { setFiltro(id); setTodos(false) }}
          >
            {txt} <span className="mem-cuenta">{data ? cuenta(id) : '–'}</span>
          </button>
        ))}
      </div>

      {error ? (
        <div className="mem-fallo" role="alert">
          <p>{motivoDe(error, 'No pude traer lo guardado. Revisa tu conexión.')}</p>
          <button type="button" className="btn small ghost" onClick={cargar}>Reintentar</button>
        </div>
      ) : !data ? (
        <Cargando n={4} />
      ) : docs.length === 0 ? (
        <Vacio texto="Todavía no hay nada aquí." detalle="Usa “Anotar algo” para guardar lo que no quieres olvidar." />
      ) : (
        <>
          <ul className="mem-docs">
            {visibles.map((d) => (
              <li key={d.id} className="mem-doc">
                <div className="mem-res-cab">
                  <Chip tipo={d.tipo} />
                  <span className="mem-fecha">{fmtFecha(d.creado_at)}</span>
                </div>
                <p className="mem-doc-titulo">{d.titulo}</p>
                <p className="mem-doc-texto">{d.texto}</p>
              </li>
            ))}
          </ul>
          {docs.length > POR_PAGINA && (
            <button type="button" className="link-btn mem-mas" onClick={() => setTodos((t) => !t)}>
              {todos ? 'Ver menos' : `Ver todo (${docs.length - POR_PAGINA} más)`}
            </button>
          )}
        </>
      )}
    </section>
  )
}

// ---------- Cómo funciona ----------
function ComoFunciona() {
  return (
    <details className="mem-como">
      <summary>
        <span className="mem-como-t">Cómo funciona por dentro</span>
        <span className="muted small">Base relacional para las cifras, base vectorial para el texto libre.</span>
      </summary>

      <div className="mem-flujo">
        <div className="nodo n-pregunta">
          <h3>Pregunta</h3>
          <p className="nodo-ej">“¿Me alcanza el pollo para mañana? ¿Y qué dijo el pollero?”</p>
        </div>
        <Flecha className="f1" />
        <div className="nodo n-agente">
          <h3>Agente <span className="nodo-sub">Gemini</span></h3>
          <p>Decide qué necesita: cifras, contexto o los dos, y llama a cada herramienta.</p>
        </div>
        <svg className="mem-rama abre" viewBox="0 0 48 100" preserveAspectRatio="none" aria-hidden="true">
          <path d="M0 50H20V25H48M20 50V75H48" fill="none" stroke="currentColor" strokeWidth="2" vectorEffect="non-scaling-stroke" />
        </svg>
        <Flecha className="f2" />
        <div className="ramas">
          <div className="nodo n-sql">
            <h3>PostgreSQL relacional</h3>
            <p>Stock, ventas, recetas y el motor de reabastecimiento.</p>
            <p className="nodo-sale">Cifras exactas con SQL</p>
            <p className="nodo-ej">Pollo: 4.5 kg en stock, alcanza para menos de 1 día.</p>
          </div>
          <div className="nodo n-vec">
            <h3>pgvector</h3>
            <p>Notas y fichas guardadas como embeddings de Gemini.</p>
            <p className="nodo-sale">Búsqueda por significado y RAG</p>
            <p className="nodo-ej">“El pollero dijo que el kilo sube 50 céntimos.” (nota)</p>
          </div>
        </div>
        <svg className="mem-rama junta" viewBox="0 0 48 100" preserveAspectRatio="none" aria-hidden="true">
          <path d="M0 25H28V50H48M0 75H28V50" fill="none" stroke="currentColor" strokeWidth="2" vectorEffect="non-scaling-stroke" />
        </svg>
        <Flecha className="f3" />
        <div className="nodo n-resp">
          <h3>Respuesta</h3>
          <p>Cifras de SQL más el contexto citado.</p>
          <p className="nodo-ej burbuja">Te quedan 4.5 kg de pollo: no alcanza para mañana. Ojo, don Julio dijo que el kilo sube S/ 0.50 desde el lunes <span className="cita">[nota]</span>.</p>
        </div>
      </div>

      <dl className="mem-claves">
        <div><dt>Relacional</dt><dd>Exacta. Para números: cuánto hay, cuánto se vendió, cuánto comprar.</dd></div>
        <div><dt>Vectorial</dt><dd>Por parecido. Cada texto es un vector; se buscan los más cercanos al de la pregunta.</dd></div>
        <div><dt>Híbrida</dt><dd>Junta palabras clave y significado con Reciprocal Rank Fusion. Con estas notas la parte de palabras le resta precisión, por eso la recomendada es por significado.</dd></div>
      </dl>
    </details>
  )
}

// ---------- Página ----------
export default function Memoria() {
  const [texto, setTexto] = useState('')
  const [consulta, setConsulta] = useState('')
  const [modo, setModo] = useState('vectorial')
  const [vista, setVista] = useState('buscar')
  const [estado, setEstado] = useState({ fase: 'inicio' })
  const [intento, setIntento] = useState(0)
  const [version, setVersion] = useState(0) // sube cuando cambia lo guardado: se vuelve a buscar

  useEffect(() => {
    if (!consulta) return
    let vigente = true
    setEstado({ fase: 'cargando' })
    const pedido = vista === 'comparar' ? api.memoriaComparar(consulta) : api.memoriaBuscar(consulta, modo, 5)
    pedido
      .then((data) => vigente && setEstado({ fase: 'listo', data, vista }))
      .catch((err) => vigente && setEstado({ fase: 'error', err }))
    return () => { vigente = false }
  }, [consulta, modo, vista, intento, version])

  function buscar(q) {
    const t = q.trim()
    if (!t) return
    setTexto(t)
    if (t === consulta) setIntento((n) => n + 1)
    else setConsulta(t)
  }

  const raices = raicesDe(consulta)
  const { fase, data, err } = estado
  const lista = fase === 'listo' && estado.vista === 'buscar' ? data.resultados ?? [] : []
  const max = Math.max(0, ...lista.map((r) => r.puntaje ?? 0))

  return (
    <div className="screen memoria">
      <div className="header mem-cab">
        <div>
          <h1>Memoria del negocio</h1>
          <p className="muted">Lo que anotas y lo que la app sabe de tus insumos y platos. Pregunta con tus palabras.</p>
        </div>
        <Volver to="/mas" />
      </div>

      <div className={`mem-grid${vista === 'comparar' ? ' ancho' : ''}`}>
        <section className="mem-principal" aria-label="Buscar en la memoria">
          <form className="mem-busca" role="search" onSubmit={(e) => { e.preventDefault(); buscar(texto) }}>
            <label htmlFor="mem-q" className="mem-busca-t">¿Qué quieres recordar?</label>
            <div className="mem-busca-fila">
              <input
                id="mem-q"
                className="input mem-input"
                type="search"
                autoComplete="off"
                value={texto}
                onChange={(e) => setTexto(e.target.value)}
                placeholder="Por ejemplo: ¿qué me dijo el pollero?"
              />
              <button type="submit" className="btn mem-ir" disabled={!texto.trim()}>Buscar</button>
            </div>
            <div className="mem-ejemplos">
              <span className="muted small">Prueba con:</span>
              {EJEMPLOS.map((q) => (
                <button key={q} type="button" className={`pill chip${consulta === q ? ' active' : ''}`} onClick={() => buscar(q)}>{q}</button>
              ))}
            </div>
          </form>

          <div className="mem-controles">
            <div className="segmentos dos mem-vistas" role="group" aria-label="Vista">
              <button type="button" className={vista === 'buscar' ? 'on' : ''} aria-pressed={vista === 'buscar'} onClick={() => setVista('buscar')}>Resultados</button>
              <button type="button" className={vista === 'comparar' ? 'on' : ''} aria-pressed={vista === 'comparar'} onClick={() => setVista('comparar')}>Comparar los tres modos</button>
            </div>

            {vista === 'buscar' && (
              <fieldset className="mem-modos">
                <legend>Cómo buscar</legend>
                {MODOS.map((m) => (
                  <label key={m.id} className={`mem-modo${modo === m.id ? ' on' : ''}`}>
                    <input type="radio" name="mem-modo" value={m.id} checked={modo === m.id} onChange={() => setModo(m.id)} />
                    <span className="mem-modo-n">
                      <span className={`mem-punto ${m.id}`} aria-hidden="true" />
                      {m.nombre}
                      {m.recomendada && <span className="mem-reco">recomendada</span>}
                    </span>
                    <span className="mem-modo-h">{m.hace}</span>
                  </label>
                ))}
              </fieldset>
            )}
          </div>

          <div className="mem-salida" aria-live="polite" aria-busy={fase === 'cargando'}>
            {fase === 'inicio' && (
              <Vacio texto="Escribe una pregunta o toca un ejemplo." detalle="Busca entre tus notas y las fichas de cada insumo y plato." />
            )}
            {fase === 'cargando' && (vista === 'comparar'
              ? <div className="mem-comparar">{MODOS.map((m) => <div key={m.id} className="mem-col"><Cargando n={3} /></div>)}</div>
              : <Cargando />)}
            {fase === 'error' && <Fallo err={err} onReintentar={() => setIntento((n) => n + 1)} />}
            {fase === 'listo' && estado.vista === 'comparar' && (
              <>
                <p className="mem-leyenda">
                  Misma pregunta, tres maneras de buscar. Lo <span className="mem-leyenda-marca">resaltado</span> lo encontró un modo y otro no.
                </p>
                <Comparar data={data} raices={raices} />
              </>
            )}
            {fase === 'listo' && estado.vista === 'buscar' && (
              lista.length ? (
                <>
                  <p className="mem-leyenda">
                    {lista.length} {lista.length === 1 ? 'resultado' : 'resultados'} · {NOMBRE_MODO[data.modo] ?? NOMBRE_MODO[modo]}
                    {typeof data.ms === 'number' && <> · {data.ms} ms</>}
                  </p>
                  <ol className="mem-lista">
                    {lista.map((r) => <Resultado key={r.id} r={r} max={max} raices={raices} />)}
                  </ol>
                </>
              ) : (
                <Vacio detalle={modo === 'palabras' ? 'Prueba “Por significado”: encuentra la idea aunque uses otras palabras.' : 'Prueba con otras palabras o anota algo nuevo.'} />
              )
            )}
          </div>
        </section>

        <aside className="mem-lateral">
          <Recuerda version={version} onCambio={() => setVersion((v) => v + 1)} />
        </aside>
      </div>

      <ComoFunciona />
    </div>
  )
}
