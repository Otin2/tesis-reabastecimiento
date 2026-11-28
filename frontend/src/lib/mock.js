// Datos de ejemplo para el MODO DEMO (sin backend): el restaurante del caso real.
// Vende un MENÚ a S/ 14 (1 entrada + 1 segundo) de lunes a sábado, ~40 menús al día.
// Unidades base: g, ml, unid. Todo vive en memoria: al recargar la página vuelve al inicio.

const DIA = 86400000
const hace = (dias) => new Date(Date.now() - dias * DIA).toISOString()
const hoyA = (h, m) => {
  const d = new Date()
  d.setHours(h, m, 0, 0)
  return d.toISOString()
}
const pausa = (ms = 250) => new Promise((r) => setTimeout(r, ms))

const PRECIO_MENU = 14
const A = 200 // arroz por plato

// Datos del caso (datos/motor_restaurante.py): [nombre, unidad base, precio por kg|L|unid, vida útil en días, presentación de compra,
// stock de ejemplo, punto de aviso, uso semanal]. El stock y el aviso están pensados para ~40 menús al día.
const INSUMOS_CASO = [
  ['Pollo', 'g', 7.0, 2, 250, 4500, 11000, 33000],
  ['Carne de res', 'g', 26.0, 2, 250, 9000, 3000, 7000],
  ['Carne molida', 'g', 18.0, 2, 250, 5000, 1500, 3500],
  ['Mondongo', 'g', 13.0, 2, 250, 4000, 2500, 5000],
  ['Arroz', 'g', 3.85, null, 1000, 40000, 12000, 38000],
  ['Fideo', 'g', 4.0, null, 1000, 12000, 4000, 10000],
  ['Papa', 'g', 4.7, null, 250, 70000, 20000, 60000],
  ['Cebolla', 'g', 5.0, null, 250, 5000, 6000, 12000],
  ['Tomate', 'g', 6.0, null, 250, 9000, 4000, 10000],
  ['Ají', 'g', 7.0, null, 250, 3000, 1000, 4000],
  ['Huevo', 'g', 8.0, null, 250, 2000, 3000, 7000],
  ['Verdura china', 'g', 8.0, null, 250, 3000, 1000, 2500],
  ['Ulluco', 'g', 6.0, null, 250, 2500, 500, 1500],
  ['Aceite', 'ml', 6.0, null, 1000, 2500, 3000, 6000],
  ['Choclo', 'unid', 3.0, null, 1, 60, 25, 60],
]

// [nombre, peso de popularidad, receta {insumo: cantidad en unidad base}]
const SEGUNDOS_CASO = [
  ['Pollo a la olla', 26, { Pollo: 250, Papa: 180, Cebolla: 30, Huevo: 20, Arroz: A }],
  ['Pollada', 30, { Pollo: 300, Papa: 200, Ají: 15, Aceite: 30, Arroz: A }],
  ['Arroz con pollo', 27, { Pollo: 250, Cebolla: 30, Ají: 15, Aceite: 15, Arroz: A }],
  ['Lomo saltado', 25, { 'Carne de res': 180, Cebolla: 80, Tomate: 80, Papa: 200, Aceite: 30, Arroz: A }],
  ['Escabeche de pollo', 13, { Pollo: 250, Cebolla: 120, Ají: 15, Aceite: 20, Huevo: 30, Arroz: A }],
  ['Tallarín rojo', 13, { Fideo: 180, 'Carne molida': 120, Tomate: 150, Cebolla: 50, Aceite: 15 }],
  ['Tallarín verde con pollo', 13, { Fideo: 180, Pollo: 250, Cebolla: 30, Aceite: 15 }],
  ['Pollo salteado', 13, { Pollo: 200, Cebolla: 80, Tomate: 80, Papa: 150, Aceite: 20, Arroz: A }],
  ['Pollo oriental', 13, { Pollo: 200, 'Verdura china': 80, Cebolla: 50, Aceite: 20, Arroz: A }],
  ['Pachamanca', 13, { Pollo: 150, 'Carne de res': 100, Papa: 200, Choclo: 0.5, Arroz: A }],
  ['Estofado de pollo', 13, { Pollo: 250, Papa: 150, Tomate: 80, Cebolla: 50, Aceite: 15, Arroz: A }],
  ['Pollo al vino', 13, { Pollo: 250, Papa: 100, Cebolla: 60, Aceite: 15, Arroz: A }],
  ['Mondonguito', 11, { Mondongo: 200, Papa: 150, Ají: 15, Cebolla: 40, Aceite: 15, Arroz: A }],
  ['Cau cau', 11, { Mondongo: 180, Papa: 200, Ají: 20, Cebolla: 40, Aceite: 15, Arroz: A }],
  ['Olluquito', 6, { 'Carne de res': 100, Ulluco: 250, Cebolla: 30, Ají: 10, Aceite: 10, Arroz: A }],
]

// Las entradas van incluidas en el menú: precio 0. [nombre, receta]
const ENTRADAS_CASO = [
  ['Papa a la huancaína', { Papa: 200, Ají: 20, Huevo: 30 }],
  ['Ocopa', { Papa: 200, Ají: 10, Huevo: 30 }],
  ['Huevo a la rusa', { Huevo: 60, Papa: 100 }],
  ['Ensalada rusa', { Papa: 120, Huevo: 30 }],
  ['Tequeños', { Aceite: 30 }],
  ['Papa con crema de pimiento', { Papa: 200, Aceite: 10 }],
  ['Salpicón de pollo', { Pollo: 100, Papa: 80, Tomate: 40, Cebolla: 30 }],
  ['Ensalada fresca', { Tomate: 80, Cebolla: 40 }],
  ['Ensalada cocida', { Papa: 100, Choclo: 0.25 }],
  ['Ensalada blanca', { Papa: 100, Cebolla: 20 }],
]

// Cómo se nombra cada plato al hablar con el asistente (se compara sin tildes y en minúsculas).
const ALIAS = {
  'Pollo a la olla': 'pollo a la olla|pollos a la olla',
  Pollada: 'pollad',
  'Arroz con pollo': 'arroz con pollo|arroces con pollo',
  'Lomo saltado': 'lomo',
  'Escabeche de pollo': 'escabeche',
  'Tallarín rojo': 'tallarin(?:es)? rojo',
  'Tallarín verde con pollo': 'tallarin(?:es)? verde',
  'Pollo salteado': 'pollo salteado|pollos salteado',
  'Pollo oriental': 'pollo oriental|pollos oriental',
  Pachamanca: 'pachamanca',
  'Estofado de pollo': 'estofado',
  'Pollo al vino': 'pollo al vino|pollos al vino',
  Mondonguito: 'mondonguito|mondongo',
  'Cau cau': 'cau cau|caucau',
  Olluquito: 'olluquito',
  'Papa a la huancaína': 'huancaina',
  Ocopa: 'ocopa',
  'Huevo a la rusa': 'huevos? a la rusa',
  'Ensalada rusa': 'ensalada rusa',
  Tequeños: 'tequeno',
  'Papa con crema de pimiento': 'papa con crema|papas con crema',
  'Salpicón de pollo': 'salpicon',
  'Ensalada fresca': 'ensalada fresca',
  'Ensalada cocida': 'ensalada cocida',
  'Ensalada blanca': 'ensalada blanca',
}

// Platos: primero las 10 entradas (ids 1 a 10), luego los 15 segundos (ids 11 a 25).
let platos = [
  ...ENTRADAS_CASO.map(([nombre], k) => ({ id: k + 1, nombre, categoria: 'Entrada', precio: 0, activo: true })),
  ...SEGUNDOS_CASO.map(([nombre], k) => ({ id: ENTRADAS_CASO.length + k + 1, nombre, categoria: 'Segundo', precio: PRECIO_MENU, activo: true })),
]

const insumos = [
  ...INSUMOS_CASO.map(([nombre, unidad, precio, vida, presentacion, stock, punto, uso], k) => ({
    id: k + 1,
    nombre,
    unidad,
    stock,
    punto_reorden: punto,
    presentacion_compra: presentacion,
    // El precio es por kg o L (se guarda por g o ml); el choclo, por unidad.
    costo_unitario: unidad === 'unid' ? precio : precio / 1000,
    uso_semanal: uso,
    ...(vida ? { vida_util_dias: vida } : {}),
  })),
  // Uso general: no entran en recetas, no descuentan stock ni generan alertas.
  { id: 16, nombre: 'Servilletas', unidad: 'unid', en_recetas: false, stock: null, presentacion_compra: 100, costo_unitario: 0.03 },
  { id: 17, nombre: 'Bolsas para llevar', unidad: 'unid', en_recetas: false, stock: null, presentacion_compra: 50, costo_unitario: 0.1 },
]

// Cuánto lleva UN plato de cada insumo (unidad base).
const recetas = {}
;[...ENTRADAS_CASO, ...SEGUNDOS_CASO.map(([n, , r]) => [n, r])].forEach(([nombre, receta]) => {
  const plato = platos.find((p) => p.nombre === nombre)
  recetas[plato.id] = Object.entries(receta).map(([ins, cantidad]) => ({ insumo_id: insumos.find((i) => i.nombre === ins).id, cantidad }))
})

// Compras recientes de lo perecible (alimentan el aviso "por vencer": el pollo y la carne duran ~2 días).
const compras = [
  { insumo_id: 1, cantidad: 12000, costo_total: 84, fecha: hace(1) },
  { insumo_id: 2, cantidad: 8000, costo_total: 208, fecha: hace(2) },
]
let sigCompra = 1
const comprasDeshacibles = new Map() // id de compra -> lo necesario para deshacerla

const item = (plato_id, cantidad) => {
  const p = platos.find((x) => x.id === plato_id)
  return { plato_id, nombre: p.nombre, cantidad, precio_unitario: p.precio }
}
const idPlato = (nombre) => platos.find((p) => p.nombre === nombre).id
let sigVenta = 3
// Cierre de hoy: 40 menús (40 segundos a S/ 14 y 40 entradas incluidas), registrados en dos tandas.
const ventasLog = [
  {
    id: 1, fecha: hoyA(14, 30), tipo: 'mesa', mesa: '', metodo_pago: 'efectivo', estado: 'activa',
    items: [
      item(idPlato('Pollada'), 6), item(idPlato('Lomo saltado'), 5), item(idPlato('Arroz con pollo'), 5), item(idPlato('Pollo a la olla'), 4), item(idPlato('Tallarín rojo'), 2),
      item(idPlato('Papa a la huancaína'), 6), item(idPlato('Ocopa'), 5), item(idPlato('Huevo a la rusa'), 5), item(idPlato('Ensalada rusa'), 5), item(idPlato('Tequeños'), 1),
    ],
  },
  {
    id: 2, fecha: hoyA(15, 40), tipo: 'mesa', mesa: '', metodo_pago: 'efectivo', estado: 'activa',
    items: [
      item(idPlato('Pollada'), 5), item(idPlato('Lomo saltado'), 4), item(idPlato('Arroz con pollo'), 4), item(idPlato('Pollo a la olla'), 3), item(idPlato('Tallarín rojo'), 2),
      item(idPlato('Papa a la huancaína'), 4), item(idPlato('Ocopa'), 4), item(idPlato('Huevo a la rusa'), 4), item(idPlato('Ensalada rusa'), 4), item(idPlato('Tequeños'), 2),
    ],
  },
].map((v) => ({ ...v, total: totalItems(v.items) }))

function totalItems(items) {
  return +items.reduce((s, it) => s + it.cantidad * it.precio_unitario, 0).toFixed(2)
}

let perdidas = 32 // costo de mermas y uso propio de la semana (suma al registrar nuevas)

// ---------- Cálculos ----------

const insumoPorId = (id) => insumos.find((i) => i.id === id)

function nivel(i) {
  if (i.stock == null || i.stock > i.punto_reorden) return null
  return i.stock <= i.punto_reorden * 0.5 ? 'Crítico' : 'Bajo'
}

// "Alcanza para X días": stock dividido entre el uso diario promedio.
const diasRestantes = (i) => (i.uso_semanal && i.stock != null ? +(i.stock / (i.uso_semanal / 7)).toFixed(1) : null)

const vista = (i) => ({
  id: i.id,
  nombre: i.nombre,
  unidad: i.unidad,
  stock: i.stock,
  punto_reorden: i.punto_reorden ?? null,
  presentacion_compra: i.presentacion_compra,
  costo_unitario: i.costo_unitario,
  en_recetas: i.en_recetas !== false,
  vida_util_dias: i.vida_util_dias ?? null,
  nivel: i.en_recetas !== false ? nivel(i) : null,
  dias_restantes: diasRestantes(i),
})

function porAgotarse() {
  return insumos
    .filter((i) => i.en_recetas !== false && nivel(i))
    .map(vista)
    .sort((a, b) => (a.nivel === b.nivel ? 0 : a.nivel === 'Crítico' ? -1 : 1))
}

// Aviso simple: asume que el stock actual viene de la última compra.
function porVencer() {
  const hoy0 = new Date()
  hoy0.setHours(0, 0, 0, 0)
  return insumos
    .filter((i) => i.vida_util_dias && i.en_recetas !== false && i.stock > 0)
    .flatMap((i) => {
      const c = compras.filter((x) => x.insumo_id === i.id).sort((a, b) => new Date(b.fecha) - new Date(a.fecha))[0]
      if (!c) return []
      const comprado = new Date(c.fecha)
      comprado.setHours(0, 0, 0, 0)
      const dias = Math.round((comprado.getTime() + i.vida_util_dias * DIA - hoy0.getTime()) / DIA)
      if (dias > 2) return []
      const estado = dias < 0 ? 'Vencido' : dias === 0 ? 'Vence hoy' : dias === 1 ? 'Vence mañana' : 'Vence en 2 días'
      return [{ insumo_id: i.id, nombre: i.nombre, unidad: i.unidad, stock: i.stock, dias_restantes: dias, estado }]
    })
    .sort((a, b) => a.dias_restantes - b.dias_restantes)
}

function detalleReceta(platoId) {
  return (recetas[platoId] ?? []).map((r) => {
    const i = insumoPorId(r.insumo_id)
    return {
      insumo_id: i.id,
      insumo: i.nombre,
      cantidad: r.cantidad,
      unidad: i.unidad,
      precio_unitario: i.costo_unitario,
      costo: +(r.cantidad * i.costo_unitario).toFixed(2),
    }
  })
}

const costoPlato = (platoId) => (recetas[platoId] ?? []).reduce((s, r) => s + r.cantidad * insumoPorId(r.insumo_id).costo_unitario, 0)

function ventasActivas() {
  return ventasLog.filter((v) => v.estado === 'activa')
}

function moverStock(items, signo) {
  items.forEach((it) => {
    ;(recetas[it.plato_id] ?? []).forEach((r) => {
      const i = insumoPorId(r.insumo_id)
      if (i.stock != null) i.stock = Math.max(0, i.stock + signo * r.cantidad * it.cantidad)
    })
  })
}

// ---------- Ganancias ----------

// Platos vendidos en una semana de referencia (~240 menús: 6 días a ~40). Cada menú lleva 1 entrada y 1 segundo.
const vendidosSemana = Object.fromEntries([
  ...ENTRADAS_CASO.map(([nombre]) => [idPlato(nombre), 24]),
  ...SEGUNDOS_CASO.map(([nombre, peso]) => [idPlato(nombre), peso]),
])
// Lunes a sábado (el domingo no abre); el sábado se vende más.
const pesoDia = [0.149, 0.157, 0.165, 0.165, 0.179, 0.185]
const DIAS = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb']

// Gastos de ejemplo. Los fijos se pagan cada mes: en un periodo cuenta la parte que le toca (días/30).
// Los de "solo esta vez" cuentan completos en el periodo actual.
let sigGasto = 100
let ultimoQuitado = null // último gasto quitado y su posición, para Deshacer
let gastos = [
  { id: 1, nombre: 'Luz', categoria: 'servicios', monto: 180, fijo: true },
  { id: 2, nombre: 'Agua', categoria: 'servicios', monto: 90, fijo: true },
  { id: 3, nombre: 'Internet', categoria: 'servicios', monto: 80, fijo: true },
  { id: 4, nombre: 'Gas', categoria: 'servicios', monto: 120, fijo: true },
  { id: 5, nombre: 'Cocinera', categoria: 'sueldos', monto: 1300, fijo: true },
  { id: 6, nombre: 'Mozo', categoria: 'sueldos', monto: 1100, fijo: true },
  { id: 7, nombre: 'Alquiler del local', categoria: 'alquiler', monto: 1200, fijo: true },
]
const GRUPO_GASTO = { alquiler: 'Alquiler', servicios: 'Servicios', sueldos: 'Sueldos', otros: 'Otros' }

// f = cuánto se vendió respecto a la semana de referencia. Es solo para que el demo tenga historia.
const PERIODOS = {
  semana: { f: 1, dias: 7, anterior: 0.92, actual: true, etiqueta: 'esta semana', previo: 'la semana pasada', barras: 'Por día' },
  semana_pasada: { f: 0.92, dias: 7, anterior: 0.85, actual: false, etiqueta: 'la semana pasada', previo: 'la semana anterior', barras: 'Por día' },
  semana_antepasada: { f: 0.85, dias: 7, anterior: 0.78, actual: false, etiqueta: 'la semana antepasada', previo: 'la semana anterior', barras: 'Por día' },
  mes: { f: 4.1, dias: 30, anterior: 3.8, actual: true, etiqueta: 'este mes', previo: 'el mes pasado', barras: 'Por semana' },
}

function costosPeriodo(costoInsumos, p, factor) {
  return [
    { id: 'insumos', grupo: 'Insumos', nombre: 'Insumos de lo vendido', monto: +costoInsumos.toFixed(2) },
    { id: 'mermas', grupo: 'Insumos', nombre: 'Mermas y uso propio', monto: +(perdidas * factor).toFixed(2) },
    ...gastos
      .filter((g) => g.fijo || p.actual)
      .map((g) => ({
        id: `g${g.id}`,
        grupo: GRUPO_GASTO[g.categoria],
        nombre: g.nombre,
        monto: g.fijo ? +((g.monto * p.dias) / 30).toFixed(2) : g.monto,
      })),
  ]
}

function calc(factor, p) {
  const filas = platos.map((pl) => {
    const receta = detalleReceta(pl.id)
    const costo = costoPlato(pl.id)
    const ganancia = pl.precio - costo
    const vendidos = Math.round((vendidosSemana[pl.id] ?? 0) * factor)
    return {
      id: pl.id,
      nombre: pl.nombre,
      precio: pl.precio,
      costo: +costo.toFixed(2),
      ganancia: +ganancia.toFixed(2),
      margen_pct: pl.precio > 0 ? +((ganancia / pl.precio) * 100).toFixed(1) : 0,
      vendidos,
      ventas_total: +(pl.precio * vendidos).toFixed(2),
      ganancia_total: +(ganancia * vendidos).toFixed(2),
      receta,
    }
  })
  const ventas = filas.reduce((s, f) => s + f.ventas_total, 0)
  const bruta = filas.reduce((s, f) => s + f.ganancia_total, 0)
  const costos = costosPeriodo(ventas - bruta, p, factor)
  return { filas, ventas, bruta, costos, neta: ventas - costos.reduce((s, c) => s + c.monto, 0) }
}

function calcularGanancias(periodo = 'semana') {
  const p = PERIODOS[periodo] ?? PERIODOS.semana
  const act = calc(p.f, p)
  const ant = calc(p.anterior, { ...p, actual: false })
  const pesos = p.dias === 30 ? [0.22, 0.25, 0.27, 0.26] : pesoDia
  const etiquetas = p.dias === 30 ? ['S1', 'S2', 'S3', 'S4'] : DIAS
  return {
    platos: act.filas.sort((a, b) => b.margen_pct - a.margen_pct),
    resumen: {
      etiqueta: p.etiqueta,
      previo: p.previo,
      dias: p.dias,
      barras_titulo: p.barras,
      ventas: +act.ventas.toFixed(2),
      costo: +(act.ventas - act.bruta).toFixed(2),
      ganancia: +act.bruta.toFixed(2),
      margen_pct: act.ventas > 0 ? +((act.bruta / act.ventas) * 100).toFixed(1) : 0,
      costos: act.costos,
      barras: etiquetas.map((etiqueta, i) => ({ etiqueta, ganancia: +(act.bruta * pesos[i]).toFixed(2) })),
      anterior: { ventas: +ant.ventas.toFixed(2), neta: +ant.neta.toFixed(2) },
    },
  }
}

// ---------- Agente: interpreta frases y PROPONE acciones (nada se guarda sin confirmar) ----------

const norm = (t) => t.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
const NUMS = { un: 1, una: 1, uno: 1, dos: 2, tres: 3, cuatro: 4, cinco: 5, seis: 6, siete: 7, ocho: 8, nueve: 9, diez: 10, once: 11, doce: 12, quince: 15, veinte: 20 }
const ER_NUM = `\\d+|${Object.keys(NUMS).join('|')}`
const aNumero = (x) => (NUMS[x] ?? parseFloat(String(x).replace(',', '.')))
const UNID = { kg: ['g', 1000], kilo: ['g', 1000], kilos: ['g', 1000], g: ['g', 1], gramos: ['g', 1], l: ['ml', 1000], litro: ['ml', 1000], litros: ['ml', 1000] }

const acciones = new Map()
const notas = []
let sigAccion = 1

function nueva(tipo, resumen, payload) {
  const id = `acc-${sigAccion++}`
  acciones.set(id, { tipo, payload })
  return { id, tipo, resumen }
}

// Insumo nombrado en la frase: primero el nombre completo ("carne molida"), luego la primera palabra ("carne" = carne de res).
function buscarInsumo(t) {
  const lista = insumos.filter((x) => x.en_recetas !== false)
  return lista.find((x) => t.includes(norm(x.nombre))) ?? lista.find((x) => t.includes(norm(x.nombre).split(' ')[0]))
}

// Plato nombrado en la frase ("lomos", "polladas", "pollo salteado").
function buscarPlato(t) {
  return platos.find((p) => new RegExp(ALIAS[p.nombre] ?? norm(p.nombre)).test(t))
}

// Busca "<cantidad> <unidad> de <insumo>" en la frase.
function cantidadInsumo(t) {
  const m = t.match(/(\d+(?:[.,]\d+)?)\s*(kg|kilos?|gramos?|g|litros?|l)\b/)
  const i = buscarInsumo(t)
  if (!m || !i) return null
  const [base, factor] = UNID[m[2]]
  if (base !== i.unidad) return null
  const n = parseFloat(m[1].replace(',', '.'))
  return { insumo: i, base: n * factor, texto: `${m[1]} ${m[2]} de ${i.nombre.toLowerCase()}` }
}

function proponer(texto) {
  const t = norm(texto)

  // Venta: "vendí 12 polladas y 8 lomos"
  if (/vend[io]|vendieron|vendimos/.test(t)) {
    const items = []
    platos.forEach((p) => {
      const m = t.match(new RegExp(`(${ER_NUM})\\s+(?:de\\s+)?(?:${ALIAS[p.nombre] ?? norm(p.nombre)})`))
      if (m) items.push({ plato_id: p.id, cantidad: aNumero(m[1]), nombre: p.nombre, precio: p.precio })
    })
    if (items.length) {
      const total = items.reduce((s, it) => s + it.cantidad * it.precio, 0)
      const resumen = `${items.map((it) => `${it.cantidad} × ${it.nombre}`).join(', ')} · S/ ${total.toFixed(2)}`
      return { accion: nueva('venta', `Venta: ${resumen}`, { items: items.map(({ plato_id, cantidad }) => ({ plato_id, cantidad })) }) }
    }
  }

  // Compra: "compré 5 kg de pollo a 11 soles el kilo" / "por 55 soles"
  if (/compre|compramos/.test(t)) {
    const c = cantidadInsumo(t)
    if (c) {
      const pr = t.match(/\b(a|por)\s+(?:s\/\s*)?(\d+(?:[.,]\d+)?)/)
      if (!pr) return { pregunta: '¿Cuánto pagaste por eso? Dímelo así: "a 11 soles el kilo" o "por 55 soles".' }
      const precio = parseFloat(pr[2].replace(',', '.'))
      const total = pr[1] === 'a' ? precio * (c.base / vista_(c.insumo)) : precio
      return {
        accion: nueva('compra', `Compra: ${c.texto} · S/ ${total.toFixed(2)}`, {
          lineas: [{ insumo_id: c.insumo.id, cantidad: c.base, costo_total: +total.toFixed(2) }],
        }),
      }
    }
  }

  // Merma o uso propio: "se malogró 1 kilo de pollo" / "usamos 2 kg de pollo para el personal"
  const propio = /personal|propio|comimos|almuerzo del/.test(t)
  if (propio || /malog|bote|perdi|se cayo|vencio|desech|se echo/.test(t)) {
    const c = cantidadInsumo(t)
    if (c) {
      const tipo = propio ? 'consumo_propio' : 'merma'
      return {
        accion: nueva(tipo, `${propio ? 'Uso propio' : 'Merma'}: ${c.texto}`, {
          insumo_id: c.insumo.id, tipo, cantidad: c.base, motivo: texto,
        }),
      }
    }
  }

  // Nota del negocio: contexto que el motor no puede saber.
  if (/^nota\b/.test(t) || /cumpleanos|feriado|evento|fiesta|reserva|no entrega|no llega|no vendra/.test(t)) {
    const limpio = texto.replace(/^nota\s*[:\-]?\s*/i, '').trim()
    return { accion: nueva('nota', `Nota: ${limpio}`, { texto: limpio }) }
  }
  return null
}

// kg o L por unidad "grande" del insumo (para precios "a X el kilo").
const fmtBase = (valor, unidad) =>
  unidad === 'unid' ? `${valor} unid` : valor >= 1000 ? `${+(valor / 1000).toFixed(2)} ${unidad === 'g' ? 'kg' : 'L'}` : `${valor} ${unidad}`
const vista_ = (i) => (i.unidad === 'unid' ? 1 : 1000)

// ---------- Menú de la semana (plan de ejemplo en memoria) ----------

const planGuardado = new Map() // fecha 'YYYY-MM-DD' -> plato_ids que la dueña guardó
const fechaDe = (ms) => new Date(ms).toISOString().slice(0, 10) // las fechas se manejan en UTC, sin horas
const msDe = (fecha) => Date.parse(`${fecha}T00:00:00Z`)

function lunesDe(fecha) {
  const d = new Date(msDe(fecha)).getUTCDay() // 0 = domingo
  return fechaDe(msDe(fecha) - ((d + 6) % 7) * DIA)
}

// Plan de ejemplo para un día sin guardar: 5 segundos que rotan cada 3 días (nunca repite el del día anterior)
// y 5 entradas que alternan cada semana.
function planPorDefecto(fecha) {
  const n = Math.floor(msDe(fecha) / DIA)
  const semana = Math.floor((n + 3) / 7)
  const segundos = platos.filter((p) => p.categoria === 'Segundo')
  const entradas = platos.filter((p) => p.categoria === 'Entrada')
  const ini = (n % 3) * 5
  return [
    ...entradas.slice((semana % 2) * 5, (semana % 2) * 5 + 5).map((p) => p.id),
    ...segundos.slice(ini, ini + 5).map((p) => p.id),
  ]
}

// ---------- API de ejemplo ----------

export const mock = {
  async login() {
    await pausa()
    return { nombre: 'Dueña (demo)' }
  },

  // Ventas
  async platos() {
    await pausa(100)
    return platos.filter((p) => p.activo).map(({ id, nombre, categoria, precio }) => ({ id, nombre, categoria, precio }))
  },
  async guardarVenta({ items, metodo_pago = 'efectivo', tipo = 'mesa', mesa = '' }) {
    await pausa()
    const venta = {
      id: sigVenta++,
      fecha: new Date().toISOString(),
      tipo,
      mesa,
      metodo_pago,
      items: items.map((it) => item(it.plato_id, it.cantidad)),
      estado: 'activa',
    }
    venta.total = totalItems(venta.items)
    ventasLog.push(venta)
    moverStock(venta.items, -1)
    return { ok: true, id: venta.id, total: venta.total }
  },
  async ventas() {
    await pausa(150)
    return [...ventasLog].sort((a, b) => new Date(b.fecha) - new Date(a.fecha))
  },
  async anularVenta(id) {
    await pausa(200)
    const v = ventasLog.find((x) => x.id === id)
    if (v && v.estado === 'activa') {
      v.estado = 'anulada'
      moverStock(v.items, +1)
    }
    return { ok: true }
  },
  async resumen() {
    await pausa(150)
    const act = ventasActivas()
    return {
      // Un menú = un segundo (las entradas van incluidas, a S/ 0): así se cuentan los platos vendidos.
      platos: act.reduce((s, v) => s + v.items.reduce((a, it) => a + (it.precio_unitario > 0 ? it.cantidad : 0), 0), 0),
      total: +act.reduce((s, v) => s + v.total, 0).toFixed(2),
      por_agotarse: porAgotarse(),
      por_vencer: porVencer(),
    }
  },

  // Menú y recetas
  async platosAdmin() {
    await pausa(150)
    return platos.map((p) => {
      const costo = costoPlato(p.id)
      return {
        ...p,
        costo: +costo.toFixed(2),
        ganancia: +(p.precio - costo).toFixed(2),
        margen_pct: p.precio > 0 ? +(((p.precio - costo) / p.precio) * 100).toFixed(1) : 0,
        receta: (recetas[p.id] ?? []).map((r) => ({ ...r })),
      }
    })
  },
  async guardarPlato(d) {
    await pausa(200)
    let id = d.id
    if (id) {
      platos = platos.map((p) => (p.id === id ? { ...p, nombre: d.nombre, categoria: d.categoria, precio: d.precio, activo: d.activo } : p))
    } else {
      id = Math.max(...platos.map((p) => p.id)) + 1
      platos.push({ id, nombre: d.nombre, categoria: d.categoria, precio: d.precio, activo: d.activo })
    }
    if (d.receta) recetas[id] = d.receta.map(({ insumo_id, cantidad }) => ({ insumo_id, cantidad }))
    return { ok: true, id }
  },

  // Menú de la semana
  async menuPlanificado(desde) {
    await pausa(150)
    const lunes = lunesDe(desde)
    const dias = Array.from({ length: 6 }, (_, k) => {
      const fecha = fechaDe(msDe(lunes) + k * DIA)
      return { fecha, plato_ids: [...(planGuardado.get(fecha) ?? planPorDefecto(fecha))] }
    })
    return { desde: lunes, dias, platos: platos.map(({ id, nombre, categoria }) => ({ id, nombre, categoria })) }
  },
  async guardarMenuDia(fecha, plato_ids) {
    await pausa(200)
    const validos = [...new Set(plato_ids)].filter((id) => platos.some((p) => p.id === id))
    planGuardado.set(fecha, validos)
    return { ok: true, fecha, platos: validos.length }
  },

  // Insumos y stock
  async insumos() {
    await pausa(100)
    return insumos.map(vista)
  },
  async crearInsumo(d) {
    await pausa(200)
    const nuevo = {
      id: Math.max(...insumos.map((i) => i.id)) + 1,
      nombre: d.nombre,
      unidad: d.unidad,
      en_recetas: d.en_recetas,
      stock: d.en_recetas ? d.stock : null,
      punto_reorden: d.en_recetas ? d.punto_reorden : undefined,
      presentacion_compra: d.presentacion_compra,
      costo_unitario: d.costo_unitario,
      vida_util_dias: d.vida_util_dias || undefined,
      uso_semanal: 0,
    }
    insumos.push(nuevo)
    return vista(nuevo)
  },
  async importarInsumos(lista) {
    await pausa(400)
    let creados = 0
    let omitidos = 0
    for (const d of lista) {
      if (insumos.some((i) => i.nombre.toLowerCase() === d.nombre.toLowerCase())) {
        omitidos++
        continue
      }
      await mock.crearInsumo(d)
      creados++
    }
    return { creados, omitidos }
  },
  // tipo: 'ajuste' (cantidad = stock real contado) | 'merma' | 'consumo_propio' (cantidad = lo que sale)
  async ajustarStock({ insumo_id, tipo, cantidad }) {
    await pausa(200)
    const i = insumoPorId(insumo_id)
    if (!i || i.stock == null) return { ok: false }
    if (tipo === 'ajuste') {
      i.stock = Math.max(0, cantidad)
    } else {
      // Igual que ajustar_stock en la base (migración 0006): sin stock no hay nada que descontar.
      if (i.stock <= 0) throw Object.assign(new Error('sin stock'), { motivo: 'No hay stock de este insumo para descontar' })
      const sale = Math.min(cantidad, i.stock)
      i.stock -= sale
      perdidas += sale * i.costo_unitario
    }
    return { ok: true, stock: i.stock }
  },
  async registrarCompra({ lineas }) {
    await pausa(300)
    const previos = [] // para poder deshacerla: costo anterior, cantidad sumada y registros creados
    const registros = []
    lineas.forEach((l) => {
      const i = insumoPorId(l.insumo_id)
      if (!i) return
      previos.push({ insumo_id: i.id, costo_unitario: i.costo_unitario, sumado: i.stock != null ? l.cantidad : 0 })
      if (i.stock != null) i.stock += l.cantidad
      i.costo_unitario = l.costo_total / l.cantidad // último precio pagado
      const r = { insumo_id: l.insumo_id, cantidad: l.cantidad, costo_total: l.costo_total, fecha: new Date().toISOString() }
      compras.push(r)
      registros.push(r)
    })
    const id = sigCompra++
    comprasDeshacibles.set(id, { previos, registros })
    return { ok: true, id }
  },
  // Deshace una compra recién guardada (solo una vez): saca lo sumado al stock,
  // devuelve el costo anterior y borra los registros (cuentan para "por vencer").
  async deshacerCompra(id) {
    await pausa(200)
    const c = comprasDeshacibles.get(id)
    if (!c) throw new Error('Esa compra ya no se puede deshacer')
    comprasDeshacibles.delete(id)
    // Al revés, por si un insumo vino dos veces: queda el costo de antes de la compra.
    ;[...c.previos].reverse().forEach((p) => {
      const i = insumoPorId(p.insumo_id)
      if (!i) return
      if (i.stock != null) i.stock = Math.max(0, i.stock - p.sumado)
      i.costo_unitario = p.costo_unitario
    })
    c.registros.forEach((r) => {
      const k = compras.indexOf(r)
      if (k >= 0) compras.splice(k, 1)
    })
    return { ok: true }
  },
  async listaCompras() {
    await pausa(200)
    // Fase 1 del PLAN: cantidad = punto_reorden × 2 − stock, redondeada a la presentación de compra.
    const lineas = porAgotarse().map((i) => {
      const cantidad = Math.ceil((i.punto_reorden * 2 - i.stock) / i.presentacion_compra) * i.presentacion_compra
      return {
        insumo_id: i.id,
        nombre: i.nombre,
        unidad: i.unidad,
        nivel: i.nivel,
        stock: i.stock,
        dias_restantes: i.dias_restantes,
        cantidad,
        presentacion_compra: i.presentacion_compra,
        costo_unitario: i.costo_unitario,
        costo_estimado: +(cantidad * i.costo_unitario).toFixed(2),
      }
    })
    return {
      fecha: new Date().toISOString().slice(0, 10),
      lineas,
      costo_total: +lineas.reduce((s, l) => s + l.costo_estimado, 0).toFixed(2),
    }
  },
  async registrarEvento() {
    return { ok: true }
  },

  async ganancias(periodo) {
    await pausa(200)
    return calcularGanancias(periodo)
  },

  // Gastos
  async gastos() {
    await pausa(100)
    return gastos.map((g) => ({ ...g }))
  },
  async crearGasto(d) {
    await pausa(150)
    const nuevo = { id: sigGasto++, nombre: d.nombre, categoria: d.categoria, monto: d.monto, fijo: d.fijo }
    // Si es el gasto que se acaba de quitar (Deshacer), vuelve a su lugar y con su id.
    const q = ultimoQuitado
    ultimoQuitado = null
    if (q && ['nombre', 'categoria', 'monto', 'fijo'].every((k) => q.gasto[k] === d[k])) {
      gastos.splice(Math.min(q.pos, gastos.length), 0, { ...q.gasto })
    } else {
      gastos.push(nuevo)
    }
    return { ok: true }
  },
  async actualizarGasto(d) {
    await pausa(100)
    gastos = gastos.map((g) => (g.id === d.id ? { ...g, monto: d.monto } : g))
    return { ok: true }
  },
  async quitarGasto(id) {
    await pausa(100)
    const pos = gastos.findIndex((g) => g.id === id)
    ultimoQuitado = pos >= 0 ? { gasto: gastos[pos], pos } : null
    gastos = gastos.filter((g) => g.id !== id)
    return { ok: true }
  },

  async confirmarAccion(id, opciones = {}) {
    await pausa(300)
    const a = acciones.get(id)
    if (!a) return { ok: false, mensaje: 'Esa acción ya no está disponible.' }
    acciones.delete(id)
    const { tipo, payload } = a
    if (tipo === 'venta') {
      const r = await mock.guardarVenta({ items: payload.items, metodo_pago: opciones.metodo_pago, tipo: opciones.tipo })
      return { ok: true, venta_id: r.id, mensaje: `Venta registrada ✓ Total S/ ${r.total.toFixed(2)}.` }
    }
    if (tipo === 'compra') {
      await mock.registrarCompra({ lineas: payload.lineas })
      return { ok: true, mensaje: 'Compra registrada ✓ El stock y el costo se actualizaron.' }
    }
    if (tipo === 'merma' || tipo === 'consumo_propio') {
      await mock.ajustarStock({ insumo_id: payload.insumo_id, tipo: payload.tipo, cantidad: payload.cantidad, motivo: payload.motivo })
      return { ok: true, mensaje: 'Anotado ✓ El stock bajó.' }
    }
    if (tipo === 'nota') {
      notas.push(payload.texto)
      return { ok: true, mensaje: 'Anotado ✓ Lo tendré en cuenta en las recomendaciones.' }
    }
    return { ok: false, mensaje: 'No sé cómo guardar eso.' }
  },
  async cancelarAccion(id) {
    acciones.delete(id)
    return { ok: true }
  },
  async chat(texto) {
    await pausa(700)
    const t = texto.toLowerCase()
    const prop = proponer(texto)
    if (prop?.pregunta) return { respuesta: prop.pregunta, funcion_usada: 'pedir_dato' }
    if (prop?.accion) return { respuesta: 'Entendí esto. ¿Lo guardo?', funcion_usada: `proponer_${prop.accion.tipo}`, accion: prop.accion }

    const enKg = (i) => (i.unidad === 'unid' ? `${i.stock} unid` : `${(i.stock / 1000).toLocaleString('es-PE')} ${i.unidad === 'g' ? 'kg' : 'L'}`)
    const insumo = buscarInsumo(norm(texto))
    if (insumo && /(por qu[eé]|porque|explica)/.test(t) && /(compr|sugier|recomiend|lista)/.test(t)) {
      const diario = (insumo.uso_semanal ?? 0) / 7
      return {
        respuesta: `De ${insumo.nombre.toLowerCase()} quedan ${enKg(insumo)} y se usan unos ${(diario / 1000).toLocaleString('es-PE', { maximumFractionDigits: 1 })} ${insumo.unidad === 'g' ? 'kg' : 'L'} al día, así que alcanza ${diasRestantes(insumo)} ${diasRestantes(insumo) === 1 ? 'día' : 'días'}. Tu aviso está en ${(insumo.punto_reorden / 1000).toLocaleString('es-PE')} ${insumo.unidad === 'g' ? 'kg' : 'L'}, por eso te lo sugiero.`,
        funcion_usada: 'explicar_compra',
      }
    }
    if (insumo && /(cu[aá]nto|queda|stock|hay)/.test(t)) {
      return {
        respuesta: `Quedan ${enKg(insumo)} de ${insumo.nombre.toLowerCase()}.`,
        funcion_usada: 'consultar_stock',
      }
    }
    if (/(agot|poco|falta|bajo)/.test(t)) {
      const l = porAgotarse().map((i) => i.nombre.toLowerCase())
      return { respuesta: `Por agotarse: ${l.join(', ')}.`, funcion_usada: 'insumos_por_agotarse' }
    }
    if (/(qu[eé] compro|qu[eé] (hay que )?compr|comprar|lista de compras)/.test(t)) {
      const { lineas } = await mock.listaCompras()
      if (!lineas.length) return { respuesta: 'Por ahora no necesitas comprar nada: todo está por encima de su aviso.', funcion_usada: 'pedido_sugerido' }
      const texto = lineas.map((l) => `${l.nombre.toLowerCase()} (${fmtBase(l.cantidad, l.unidad)})`).join(', ')
      return { respuesta: `Te conviene comprar: ${texto}. Todo suma unos S/ ${lineas.reduce((s, l) => s + l.costo_estimado, 0).toFixed(2)}.`, funcion_usada: 'pedido_sugerido' }
    }
    if (/(sale m[aá]s|m[aá]s vend|vend)/.test(t) || /plato/.test(t)) {
      const top = platos.filter((p) => p.precio > 0).reduce((a, b) => ((vendidosSemana[b.id] ?? 0) > (vendidosSemana[a.id] ?? 0) ? b : a))
      return { respuesta: `${top.nombre} es el plato que más sale esta semana.`, funcion_usada: 'ventas_por_plato' }
    }
    if (/(margen|ganancia)/.test(t)) {
      const p = buscarPlato(norm(texto)) ?? platos.find((x) => x.nombre === 'Lomo saltado')
      const costo = costoPlato(p.id)
      return {
        respuesta: p.precio > 0
          ? `${p.nombre} deja S/ ${(p.precio - costo).toFixed(2)} por plato, un margen de ${(((p.precio - costo) / p.precio) * 100).toFixed(1)} %.`
          : `${p.nombre} va incluida en el menú de S/ ${PRECIO_MENU}: cada una cuesta S/ ${costo.toFixed(2)}.`,
        funcion_usada: 'margen_por_plato',
      }
    }
    return { respuesta: 'Solo puedo ayudarte con el inventario y las ventas del restaurante.', funcion_usada: 'fuera_de_tema' }
  },
}
