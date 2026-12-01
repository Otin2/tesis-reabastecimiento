import { useEffect } from 'react'
import { Navigate, Route, Routes } from 'react-router-dom'
import { precargar } from './lib/api'
import { useAuth } from './lib/auth'
import { BarraLateral, BottomNav } from './components/ui'
import Login from './pages/Login'
import Inicio from './pages/Inicio'
import RegistrarVenta from './pages/RegistrarVenta'
import Asistente from './pages/Asistente'
import Ganancias from './pages/Ganancias'
import ListaCompras from './pages/ListaCompras'
import Ajustes from './pages/Ajustes'
import RegistrarCompra from './pages/RegistrarCompra'
import Mas from './pages/Mas'
import Menu from './pages/Menu'
import MenuEditor from './pages/MenuEditor'
import MenuSemana from './pages/MenuSemana'
import Memoria from './pages/Memoria'
import Insumos from './pages/Insumos'
import VentasHoy from './pages/VentasHoy'
import Gastos from './pages/Gastos'

export default function App() {
  const { user, cargando } = useAuth()
  // Al entrar, se traen en segundo plano los datos de las pantallas principales.
  useEffect(() => {
    if (user) precargar()
  }, [user])
  if (cargando) return null

  if (!user) {
    return (
      <div className="app app-login">
        <Routes>
          <Route path="*" element={<Login />} />
        </Routes>
      </div>
    )
  }

  return (
    <div className="app app-shell">
      <a href="#contenido" className="saltar">Saltar al contenido</a>
      <BarraLateral />
      <main id="contenido" className="principal" tabIndex={-1}>
      <Routes>
        <Route path="/" element={<Inicio />} />
        <Route path="/vender" element={<RegistrarVenta />} />
        <Route path="/asistente" element={<Asistente />} />
        <Route path="/ganancias" element={<Ganancias />} />
        <Route path="/lista" element={<ListaCompras />} />
        <Route path="/lista/comprar" element={<RegistrarCompra />} />
        <Route path="/ajustes" element={<Ajustes />} />
        <Route path="/mas" element={<Mas />} />
        <Route path="/menu" element={<Menu />} />
        <Route path="/menu/:id" element={<MenuEditor />} />
        <Route path="/menu-semana" element={<MenuSemana />} />
        <Route path="/memoria" element={<Memoria />} />
        <Route path="/insumos" element={<Insumos />} />
        <Route path="/ventas" element={<VentasHoy />} />
        <Route path="/gastos" element={<Gastos />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
      </main>
      <BottomNav />
    </div>
  )
}
