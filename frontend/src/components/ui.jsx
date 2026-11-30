import { Link, NavLink, useLocation } from 'react-router-dom'

export const Tarjeta = ({ className = '', children, ...p }) => (
  <div className={`card ${className}`} {...p}>{children}</div>
)

// nivel: 'Crítico' | 'Bajo' | otro (verde). texto reemplaza lo que se muestra.
export const Pill = ({ nivel, texto }) => (
  <span className={`pill ${nivel === 'Crítico' ? 'critico' : nivel === 'Bajo' ? 'bajo' : 'ok'}`}>{texto ?? nivel}</span>
)

export const BotonPrimario = ({ variante = '', className = '', children, ...p }) => (
  <button className={`btn ${variante} ${className}`} {...p}>{children}</button>
)

// Enlace con aspecto de botón: un solo elemento interactivo (no un botón dentro de un enlace).
export const BotonEnlace = ({ to, variante = '', className = '', children, ...p }) => (
  <Link to={to} className={`btn ${variante} ${className}`} {...p}>{children}</Link>
)

// "Volver" igual en todas las pantallas.
// Medidor de stock: llega hasta el doble del punto de aviso (lo que se repone); la marca es el punto de aviso.
export const Medidor = ({ stock, punto, nivel }) => {
  if (!(punto > 0)) return null
  const pct = Math.min(100, Math.max(2, (stock / (punto * 2)) * 100))
  return (
    <div className="medidor" aria-hidden="true">
      <i className={nivel === 'Crítico' ? 'critico' : nivel === 'Bajo' ? 'bajo' : 'ok'} style={{ width: `${pct}%` }} />
      <b />
    </div>
  )
}

export const Volver = ({ to }) => <Link to={to} className="link-btn volver">Volver</Link>

export const Burbuja = ({ rol, children }) => <div className={`bubble ${rol}`}>{children}</div>

const icon = (d) => (
  <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round">{d}</svg>
)
export const Icons = {
  inicio: icon(<><path d="M3 11l9-8 9 8" /><path d="M5 10v10h14V10" /></>),
  vender: icon(<><circle cx="9" cy="20" r="1" /><circle cx="18" cy="20" r="1" /><path d="M2 3h3l2.7 12.4a2 2 0 002 1.6h7.7a2 2 0 002-1.5L21 7H6" /></>),
  asistente: icon(<path d="M21 12a8 8 0 01-11.5 7.2L4 21l1.8-5.5A8 8 0 1121 12z" />),
  ganancias: icon(<><path d="M3 3v18h18" /><path d="M7 15l4-4 3 3 5-6" /></>),
  ajustes: icon(<><circle cx="12" cy="12" r="3" /><path d="M19.4 15a1.65 1.65 0 00.33 1.82l.06.06a2 2 0 11-2.83 2.83l-.06-.06a1.65 1.65 0 00-1.82-.33 1.65 1.65 0 00-1 1.51V21a2 2 0 11-4 0v-.09a1.65 1.65 0 00-1-1.51 1.65 1.65 0 00-1.82.33l-.06.06a2 2 0 11-2.83-2.83l.06-.06a1.65 1.65 0 00.33-1.82 1.65 1.65 0 00-1.51-1H3a2 2 0 110-4h.09a1.65 1.65 0 001.51-1 1.65 1.65 0 00-.33-1.82l-.06-.06a2 2 0 112.83-2.83l.06.06a1.65 1.65 0 001.82.33h0a1.65 1.65 0 001-1.51V3a2 2 0 114 0v.09a1.65 1.65 0 001 1.51h0a1.65 1.65 0 001.82-.33l.06-.06a2 2 0 112.83 2.83l-.06.06a1.65 1.65 0 00-.33 1.82v0a1.65 1.65 0 001.51 1H21a2 2 0 110 4h-.09a1.65 1.65 0 00-1.51 1z" /></>),
  mas: icon(<><circle cx="5" cy="12" r="1.5" /><circle cx="12" cy="12" r="1.5" /><circle cx="19" cy="12" r="1.5" /></>),
  menu: icon(<><path d="M4 19.5A2.5 2.5 0 016.5 17H20" /><path d="M4 4.5A2.5 2.5 0 016.5 2H20v20H6.5A2.5 2.5 0 014 19.5z" /></>),
  calendario: icon(<><rect x="3" y="4" width="18" height="17" rx="2" /><path d="M3 10h18" /><path d="M8 2v4" /><path d="M16 2v4" /></>),
  insumos: icon(<><path d="M21 8l-9-5-9 5v8l9 5 9-5z" /><path d="M3 8l9 5 9-5" /><path d="M12 13v8" /></>),
  lista: icon(<><path d="M9 5H7a2 2 0 00-2 2v12a2 2 0 002 2h10a2 2 0 002-2V7a2 2 0 00-2-2h-2" /><rect x="9" y="3" width="6" height="4" rx="1" /><path d="M9 13l2 2 4-4" /></>),
  ventas: icon(<><path d="M5 3h14v18l-3-2-2 2-2-2-2 2-2-2-3 2z" /><path d="M9 8h6" /><path d="M9 12h6" /></>),
  gastos: icon(<><circle cx="12" cy="12" r="9" /><path d="M14.5 9a2.5 2.5 0 00-2.5-1.5c-1.4 0-2.5.8-2.5 2s1 1.7 2.5 2 2.5.8 2.5 2-1.1 2-2.5 2A2.5 2.5 0 019.5 15" /><path d="M12 6v1.5M12 16.5V18" /></>),
  memoria: icon(<><path d="M5 4h9a2 2 0 012 2v3" /><path d="M5 4v15a1 1 0 001 1h6" /><path d="M8 8h5" /><path d="M8 12h3" /><circle cx="16.5" cy="15.5" r="3.5" /><path d="M19 18l2 2" /></>),
  enviar: icon(<><path d="M22 2L11 13" /><path d="M22 2l-7 20-4-9-9-4z" /></>),
  logo: icon(<><path d="M21 8l-9-5-9 5v8l9 5 9-5z" /><path d="M3 8l9 5 9-5" /><path d="M12 13v8" /></>),
}

// "Más" queda resaltada en todas las pantallas que cuelgan de ella.
const RUTAS_MAS = ['/mas', '/lista', '/menu', '/insumos', '/ventas', '/gastos', '/ajustes', '/memoria']

export function BottomNav() {
  const { pathname } = useLocation()
  const items = [
    ['/', 'Inicio', Icons.inicio],
    ['/vender', 'Vender', Icons.vender],
    ['/asistente', 'Asistente', Icons.asistente],
    ['/ganancias', 'Ganancias', Icons.ganancias],
    ['/mas', 'Más', Icons.mas],
  ]
  return (
    <nav className="nav">
      {items.map(([to, label, ic]) => (
        <NavLink
          key={to}
          to={to}
          end={to === '/'}
          className={({ isActive }) =>
            (to === '/mas' ? RUTAS_MAS.some((r) => pathname.startsWith(r)) : isActive) ? 'active' : ''
          }
        >
          {ic}
          {label}
        </NavLink>
      ))}
    </nav>
  )
}
