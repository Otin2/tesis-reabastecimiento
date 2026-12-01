import { useEffect } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { Icons } from '../components/ui'

const ENLACES = [
  ['/lista', Icons.lista, 'Lista de compras', 'Qué comprar según tu stock y registrar lo comprado'],
  ['/ventas', Icons.ventas, 'Ventas de hoy', 'Ver, anular y cierre de caja'],
  ['/gastos', Icons.gastos, 'Gastos', 'Servicios, sueldos y alquiler para la ganancia neta'],
  ['/menu', Icons.menu, 'Menú y recetas', 'Crear platos, editar recetas y activar los del día'],
  ['/menu-semana', Icons.calendario, 'Menú de la semana', 'Elegir qué entradas y segundos hay cada día'],
  ['/memoria', Icons.memoria, 'Memoria del negocio', 'Anotar y encontrar lo que te dijeron o aprendiste'],
  ['/insumos', Icons.insumos, 'Insumos y stock', 'Contar stock, mermas, uso propio e importar'],
  ['/ajustes', Icons.ajustes, 'Ajustes', 'Tema, cuenta y datos'],
]

// En tablet y escritorio todo está en la barra lateral: esta página solo existe en el celular
const ANCHO = '(min-width: 768px)'

export default function Mas() {
  const navigate = useNavigate()
  useEffect(() => {
    const mq = window.matchMedia(ANCHO)
    const revisar = () => { if (mq.matches) navigate('/', { replace: true }) }
    revisar()
    mq.addEventListener('change', revisar)
    return () => mq.removeEventListener('change', revisar)
  }, [navigate])

  return (
    <div className="screen media">
      <h1>Más</h1>
      <div className="mas-grid">
      {ENLACES.map(([to, ic, titulo, sub]) => (
        <Link key={to} to={to} className="card enlace-fila">
          <span className="enlace-ic">{ic}</span>
          <span className="enlace-txt">
            <span className="row-title">{titulo}</span>
            <span className="muted small">{sub}</span>
          </span>
          <span className="muted" aria-hidden>›</span>
        </Link>
      ))}
      </div>
    </div>
  )
}
