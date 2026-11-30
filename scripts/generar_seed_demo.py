"""Genera supabase/seed_demo.sql a partir de los datos del caso (datos/).

Fuentes (todas locales, sin red):
  datos/caso.py                  diccionarios INSUMOS, SEGUNDOS y ENTRADAS (módulo de solo datos)
  datos/ventas_sinteticas.csv    fecha,tipo,plato,cantidad (lunes a sábado, 26 semanas)
  datos/plan_menu.json           menú planificado por fecha (segundos y entradas)

Uso (desde la raíz del repo):
  .venv/bin/python scripts/generar_seed_demo.py

El SQL resultante no lleva fechas fijas: las ventas y el plan se desplazan DENTRO del SQL según el día
en que se ejecuta (ver los comentarios del archivo generado). Por eso el seed sirve cualquier día.
"""

import csv
import importlib.util
import json
import math
import re
from collections import defaultdict
from datetime import date, timedelta
from decimal import Decimal
from pathlib import Path

RAIZ = Path(__file__).resolve().parent.parent
DATOS = RAIZ / "datos"
SALIDA = RAIZ / "supabase" / "seed_demo.sql"

SEMANAS_PUNTO_REORDEN = 4   # el punto de reorden usa el consumo de las últimas 4 semanas del CSV
DIAS_OPERATIVOS_SEMANA = 6  # lunes a sábado
Z_CARNES = Decimal("0.5")   # nivel de servicio bajo para lo que dura 2 días
Z_RESTO = Decimal("1.65")

# Stock con el que queda cada insumo al final del seed, como múltiplo del punto de reorden.
# Menos de 1 = bajo el punto de aviso (4 insumos, uno de ellos Crítico: <= 0.5); más de 1 = holgado.
FACTOR_STOCK = {
    "Arroz": 0.45, "Aceite": 0.80, "Tomate": 0.70, "Verdura china": 0.60,   # bajo el punto de reorden
    "Pollo": 1.60, "Carne de res": 1.50, "Carne molida": 1.40, "Mondongo": 1.50,
    "Fideo": 1.50, "Papa": 1.70, "Cebolla": 1.40, "Ají": 1.60,
    "Huevo": 1.50, "Ulluco": 1.80, "Choclo": 1.50,
}

# Proveedores de ejemplo y qué insumos le compra cada uno.
PROVEEDORES = [
    ("Carnicería Doña Rosa", "999 111 222", "lunes, miércoles y viernes", 1,
     ["Pollo", "Carne de res", "Carne molida", "Mondongo"]),
    ("Mercado Mayorista", "999 333 444", "todos los días", 1,
     ["Papa", "Cebolla", "Tomate", "Ají", "Verdura china", "Ulluco", "Choclo"]),
    ("Bodega Don Lucho", "999 555 666", "martes y viernes", 2,
     ["Arroz", "Fideo", "Huevo", "Aceite"]),
]

# Cuándo se compró por última vez cada insumo (días antes de hoy). Las carnes duran 2 días, así que
# comprarlas ayer o anteayer las deja "por vencer". Lo demás se compró hace 2 a 5 días.
DIAS_ULTIMA_COMPRA = {
    "Pollo": 1, "Carne molida": 1, "Carne de res": 2, "Mondongo": 2,
    "Arroz": 4, "Fideo": 4, "Aceite": 4, "Huevo": 3,
    "Papa": 3, "Cebolla": 3, "Tomate": 2, "Ají": 3, "Verdura china": 2, "Ulluco": 5, "Choclo": 3,
}

# Mermas y uso propio de ejemplo: (insumo, tipo, cantidad con signo, motivo, días antes de hoy)
MOVIMIENTOS_EJEMPLO = [
    ("Tomate", "merma", -1200, "Se malogró", 2),
    ("Pollo", "consumo_propio", -1500, "Almuerzo del personal", 3),
    ("Verdura china", "merma", -400, "Se marchitó", 1),
]

GASTOS_FIJOS = [  # igual que el seed anterior
    ("Luz", "servicios", 180, 5), ("Agua", "servicios", 90, 8), ("Internet", "servicios", 80, 10),
    ("Gas", "servicios", 120, 15), ("Cocinera", "sueldos", 1300, 30), ("Mozo", "sueldos", 1100, 30),
    ("Alquiler del local", "alquiler", 1200, 1),
]


def cargar_caso():
    """Importa datos/caso.py por ruta (sin tocar sys.path ni ejecutar motor_restaurante.py)."""
    spec = importlib.util.spec_from_file_location("caso", DATOS / "caso.py")
    modulo = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(modulo)
    return modulo


def leer_ventas():
    with open(DATOS / "ventas_sinteticas.csv", newline="", encoding="utf-8") as f:
        return [(date.fromisoformat(r["fecha"]), r["tipo"], r["plato"], int(r["cantidad"]))
                for r in csv.DictReader(f)]


def leer_plan():
    with open(DATOS / "plan_menu.json", encoding="utf-8") as f:
        return json.load(f)


# ---------- Formato SQL ----------

def lit(texto):
    """Literal de texto SQL."""
    return "'" + str(texto).replace("'", "''") + "'"


def num(x):
    """Número SQL sin notación científica."""
    d = Decimal(str(x))
    d = d.normalize()
    return format(d, "f")


def costo_unitario(unidad, precio):
    """Precio de compra por kg|L (g y ml) o por unidad → costo por unidad base."""
    p = Decimal(str(precio))
    return p / 1000 if unidad in ("g", "ml") else p


# ---------- Cálculos a partir de los datos ----------

def receta_de(caso, plato):
    return caso.SEGUNDOS[plato][1] if plato in caso.SEGUNDOS else caso.ENTRADAS[plato]


def validar(caso, ventas, plan):
    """Falla con un mensaje claro si los datos no cuadran (mejor aquí que al ejecutar el SQL)."""
    platos = list(caso.SEGUNDOS) + list(caso.ENTRADAS)
    assert len(set(platos)) == len(platos), "Hay un plato repetido entre ENTRADAS y SEGUNDOS"
    for nombre in list(caso.INSUMOS) + platos:
        assert "|" not in nombre and ";" not in nombre and "\n" not in nombre, f"Nombre con separador: {nombre}"
    for p in platos:
        for ins in receta_de(caso, p):
            assert ins in caso.INSUMOS, f"La receta de {p} usa un insumo inexistente: {ins}"
    for _, tipo, plato, cant in ventas:
        assert plato in platos, f"El CSV tiene un plato desconocido: {plato}"
        assert (tipo == "segundo") == (plato in caso.SEGUNDOS), f"Tipo incoherente en el CSV: {plato}"
        assert cant > 0
    dias = sorted({v[0] for v in ventas})
    assert all(d.isoweekday() <= 6 for d in dias), "El CSV tiene ventas en domingo"
    # Semanas completas: de un lunes a un sábado. El ciclo incluye el domingo final (sin ventas).
    assert dias[0].isoweekday() == 1 and dias[-1].isoweekday() == 6, "El CSV debe ir de un lunes a un sábado"
    ciclo = (dias[-1] - dias[0]).days + 2
    assert ciclo % 7 == 0
    assert len(dias) == ciclo // 7 * 6, "Falta algún día operativo en el CSV"
    plan_por_fecha = {p["fecha"]: p for p in plan}
    assert set(plan_por_fecha) == {d.isoformat() for d in dias}, "plan_menu.json y el CSV no cubren las mismas fechas"
    for p in plan:
        vendidos = {(t, n) for f, t, n, _ in ventas if f.isoformat() == p["fecha"]}
        esperado = {("segundo", s) for s in p["segundos"]} | {("entrada", e) for e in p["entradas"]}
        assert vendidos == esperado, f"El plan y las ventas no coinciden el {p['fecha']}"
    return dias, ciclo


def consumo_ultimas_semanas(caso, ventas, dias):
    """Consumo diario promedio por insumo en los últimos 4 × 6 días operativos del CSV."""
    ultimos = set(dias[-SEMANAS_PUNTO_REORDEN * DIAS_OPERATIVOS_SEMANA:])
    total = defaultdict(float)
    for f, _, plato, cant in ventas:
        if f in ultimos:
            for ins, q in receta_de(caso, plato).items():
                total[ins] += q * cant
    return {ins: total[ins] / len(ultimos) for ins in caso.INSUMOS}


def redondear_arriba(valor, presentacion):
    """Hacia arriba al múltiplo de la presentación de compra."""
    return int(math.ceil(round(valor / presentacion, 6)) * presentacion)


def calcular_insumos(caso, ventas, dias):
    uso = consumo_ultimas_semanas(caso, ventas, dias)
    filas = {}
    for nombre, (unidad, precio, cada, vida, pres) in caso.INSUMOS.items():
        punto = redondear_arriba(uso[nombre] * cada, pres)
        stock = int(round(punto * FACTOR_STOCK[nombre] / pres)) * pres  # en presentaciones enteras
        factor = FACTOR_STOCK[nombre]
        assert (stock < punto) == (factor < 1), f"El stock objetivo de {nombre} no queda del lado esperado"
        filas[nombre] = dict(unidad=unidad, precio=precio, cada=cada, vida=vida, pres=pres,
                             costo=costo_unitario(unidad, precio), punto=punto, stock=stock,
                             z=Z_CARNES if nombre in ("Pollo", "Carne de res", "Carne molida", "Mondongo") else Z_RESTO)
    return filas


# ---------- Armado del SQL ----------

def sql_proveedores(insumos):
    bloques = []
    for i, (nombre, tel, entrega, lead, _) in enumerate(PROVEEDORES, 1):
        bloques.append(
            f"  insert into public.proveedores (restaurante_id, nombre, telefono, dias_entrega, lead_time_dias)\n"
            f"    values (rest, {lit(nombre)}, {lit(tel)}, {lit(entrega)}, {lead}) returning id into p{i};")
    return "\n".join(bloques)


def proveedor_de(nombre):
    for i, (_, _, _, _, lista) in enumerate(PROVEEDORES, 1):
        if nombre in lista:
            return f"p{i}"
    raise KeyError(nombre)


def sql_insumos(insumos):
    lineas = []
    for nombre, f in insumos.items():
        vida = f["vida"] if f["vida"] is not None else "null"
        lineas.append(
            f"    (rest, {lit(nombre)}, {lit(f['unidad'])}, {num(f['costo'])}, {f['punto']}, {f['pres']}, "
            f"{vida}, {f['cada']}, {num(f['z'])}, {proveedor_de(nombre)}, true)")
    return ",\n".join(lineas)


def sql_platos(caso):
    lineas = [f"    (rest, {lit(n)}, 'Entrada', 0)" for n in caso.ENTRADAS]
    lineas += [f"    (rest, {lit(n)}, 'Segundo', {caso.PRECIO_SEGUNDO})" for n in caso.SEGUNDOS]
    return ",\n".join(lineas)


def sql_recetas(caso):
    lineas = []
    for plato in list(caso.ENTRADAS) + list(caso.SEGUNDOS):
        items = ",".join(f"({lit(plato)},{lit(ins)},{num(q)})" for ins, q in receta_de(caso, plato).items())
        lineas.append("    " + items)
    return ",\n".join(lineas)


def sql_csv_ventas(ventas):
    return "\n".join(f"{f.isoformat()}|{t}|{n}|{c}" for f, t, n, c in ventas)


def sql_csv_plan(plan):
    return "\n".join(f"{p['fecha']}|{';'.join(p['segundos'])}|{';'.join(p['entradas'])}" for p in plan)


def sql_compras(insumos):
    lineas = []
    for nombre, dias in sorted(DIAS_ULTIMA_COMPRA.items(), key=lambda kv: (kv[1], kv[0])):
        # Se compra para cubrir R días: la misma cantidad del punto de reorden.
        lineas.append(f"    ({lit(nombre)}, {insumos[nombre]['punto']}, {dias})")
    return ",\n".join(lineas)


def sql_movimientos():
    return ",\n".join(f"    ({lit(n)}, {lit(t)}, {c}, {lit(m)}, {d})" for n, t, c, m, d in MOVIMIENTOS_EJEMPLO)


def sql_stock(insumos):
    return ",\n".join(f"    ({lit(n)}, {f['stock']})" for n, f in insumos.items())


def sql_precios(insumos):
    return ",\n".join(f"    ({lit(n)}, {num(f['costo'])})" for n, f in insumos.items())


def sql_gastos_fijos():
    return ",\n".join(f"    (rest, {lit(n)}, {lit(c)}, {m}, {d})" for n, c, m, d in GASTOS_FIJOS)


PLANTILLA = r"""-- =====================================================================
-- seed_demo.sql — datos para la cuenta DEMO con el restaurante REAL DEL CASO
--
-- ARCHIVO GENERADO: no editar a mano. Se regenera con
--     .venv/bin/python scripts/generar_seed_demo.py
-- a partir de datos/caso.py, datos/ventas_sinteticas.csv y datos/plan_menu.json.
-- Requiere la migración 0009 (categorías Entrada y Segundo, insumos.cada_dias y z, menu_planificado).
--
-- Restaurante: menú de S/ 14 = entrada + segundo, de lunes a sábado.
--   * __N_ENTRADAS__ entradas (precio 0: van incluidas en el menú) y __N_SEGUNDOS__ segundos (precio __PRECIO__), con sus recetas.
--   * __N_INSUMOS__ insumos en unidad base (g, ml, unid) con su presentación de compra, vida útil, cada cuántos
--     días se compra (cada_dias = R) y z (0.5 en las carnes, que duran 2 días; 1.65 en el resto).
--   * __N_DIAS__ días operativos de ventas (__SEMANAS__ semanas): UNA venta por día (cierre del día, 21:00 de Lima,
--     efectivo, mesa) con un renglón por plato. El trigger de venta_detalle descuenta el stock por receta.
--   * Menú planificado de esos días y de los próximos 14.
--   * Compras recientes (las carnes ayer o anteayer: quedan "por vencer"), mermas, gastos fijos y una nota.
--   * Stock final fijado con un movimiento 'ajuste' por insumo: 4 insumos bajo su punto de reorden.
--
-- NO crea usuarios ni borra la fila del restaurante ni sus perfiles (hay usuarios vinculados).
-- Se puede ejecutar cuantas veces se quiera: si "Restaurante Demo" existe, VACÍA solo sus datos y los
-- vuelve a cargar; si no existe, lo crea. Si hubiera más de uno con ese nombre, se detiene con un error.
-- No toca ningún otro restaurante: la cuenta real de la hermana queda aparte.
--
-- Fechas relativas a hoy (hora de Lima), calculadas AQUÍ y no al generar el archivo:
--   El CSV va del __PRIMER_DIA__ (lunes) al __ULTIMO_DIA__ (sábado) = __CICLO__ días = __SEMANAS__ semanas exactas.
--   S = 7 × techo((hoy − __ULTIMO_DIA__) / 7) días. Es múltiplo de 7, así que cada día conserva su día de la
--   semana. Cada fecha del CSV se mueve S días y, si queda después de hoy, se le restan __CICLO__ días: el
--   historial es circular y termina hoy (o el sábado anterior si hoy es domingo, que no se vende).
--   Como el CSV tiene semanas completas, el reciclado no deja huecos ni días repetidos.
--   Ejemplo (hoy = __EJ_HOY__): S = __EJ_S__; el __ULTIMO_DIA__ pasa al __EJ_ULT__ (futuro) y retrocede a __EJ_RETRO__;
--   el último día con ventas queda en hoy.
--   El plan de los próximos 14 días copia el plan del día f − __CICLO__ (que existe gracias al ciclo).
--
-- Después de cargar, "supabase/refrescar_demo.sql" mueve las fechas hacia adelante cuando pasan los días.
-- =====================================================================

do $$
declare
  rest uuid;
  v_n int;                                                   -- cuántos "Restaurante Demo" hay
  p1 bigint; p2 bigint; p3 bigint;                           -- proveedores
  hoy date := (now() at time zone 'America/Lima')::date;
  s int;                                                     -- días que se mueven las fechas del CSV
  n_detalle int; n_esperado int; n_plan int; n_plan_futuro int;
  n_ventas int; n_movs int; n_compras int;
  v_resumen jsonb;

  -- Ventas del caso: fecha|tipo|plato|cantidad (una línea por plato y día).
  v_ventas constant text := $csv$__CSV_VENTAS__$csv$;

  -- Menú planificado del caso: fecha|segundos separados por ;|entradas separadas por ;
  v_plan constant text := $csv$__CSV_PLAN__$csv$;
begin
  -- 1) Restaurante: se busca, y si no existe se crea. Nunca se borra.
  select count(*), min(id::text)::uuid into v_n, rest from public.restaurantes where nombre = 'Restaurante Demo';
  if v_n > 1 then
    raise exception 'Hay % restaurantes llamados "Restaurante Demo". Dejar uno solo antes de cargar el seed.', v_n;
  elsif v_n = 0 then
    insert into public.restaurantes (nombre) values ('Restaurante Demo') returning id into rest;
  end if;

  -- 2) Vaciar SOLO los datos de ese restaurante, en un orden que respeta las llaves foráneas
  --    (varias son ON DELETE RESTRICT: no se puede borrar un plato con ventas ni un insumo con recetas,
  --    compras o movimientos). No se toca la fila del restaurante ni perfiles.
  delete from public.movimientos_inventario where restaurante_id = rest;
  delete from public.venta_detalle where venta_id in (select id from public.ventas where restaurante_id = rest);
  delete from public.ventas where restaurante_id = rest;
  delete from public.compras where restaurante_id = rest;
  delete from public.recetas where plato_id in (select id from public.platos where restaurante_id = rest);
  delete from public.menu_planificado where restaurante_id = rest;
  delete from public.platos where restaurante_id = rest;
  delete from public.insumos where restaurante_id = rest;
  delete from public.proveedores where restaurante_id = rest;
  delete from public.gastos where restaurante_id = rest;
  delete from public.gastos_fijos where restaurante_id = rest;
  delete from public.notas_negocio where restaurante_id = rest;
  delete from public.documentos where restaurante_id = rest;     -- memoria vectorial (0010): se rearma con scripts/cargar_memoria_demo.py
  delete from public.acciones_pendientes where restaurante_id = rest;
  delete from public.log_chat where restaurante_id = rest;
  delete from public.lista_compras_eventos where restaurante_id = rest;

  -- 3) Proveedores de ejemplo
__PROVEEDORES__

  -- 4) Insumos (unidad base). costo_unitario = precio por kg o L / 1000 (g y ml) o precio por unidad.
  --    punto_reorden = consumo diario promedio de las últimas 4 semanas del CSV × cada_dias,
  --    redondeado hacia arriba a la presentación de compra (calculado por el generador).
  --    El stock real se fija al final con un ajuste.
  insert into public.insumos (restaurante_id, nombre, unidad, costo_unitario, punto_reorden, presentacion_compra,
                              vida_util_dias, cada_dias, z, proveedor_id, en_recetas) values
__INSUMOS__;

  -- 5) Platos: las entradas van incluidas en el menú (precio 0); el segundo cuesta el precio del menú.
  insert into public.platos (restaurante_id, nombre, categoria, precio) values
__PLATOS__;

  -- 6) Recetas (cuánto lleva UN plato; las cantidades vienen de datos/caso.py).
  insert into public.recetas (plato_id, insumo_id, cantidad)
  select p.id, i.id, x.c
  from (values
__RECETAS__
  ) x(plato, insumo, c)
  join public.platos p on p.nombre = x.plato and p.restaurante_id = rest
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest;

  -- 7) Fechas: S múltiplo de 7 (conserva el día de la semana) y, si pasa de hoy, se retroceden __CICLO__ días.
  s := 7 * ceil((hoy - date '__ULTIMO_DIA__')::numeric / 7)::int;

  drop table if exists pg_temp._ventas_csv;
  drop table if exists pg_temp._plan_csv;
  create temp table _ventas_csv (fecha date not null, tipo text not null, plato text not null, cantidad int not null)
    on commit drop;
  create temp table _plan_csv (fecha date not null, plato text not null) on commit drop;

  insert into _ventas_csv (fecha, tipo, plato, cantidad)
  select case when x.f + s > hoy then x.f + s - __CICLO__ else x.f + s end, x.tipo, x.plato, x.cantidad
  from (
    select split_part(l, '|', 1)::date as f, split_part(l, '|', 2) as tipo,
           split_part(l, '|', 3) as plato, split_part(l, '|', 4)::int as cantidad
    from string_to_table(v_ventas, E'\n') l where l <> ''
  ) x;

  insert into _plan_csv (fecha, plato)
  select case when x.f + s > hoy then x.f + s - __CICLO__ else x.f + s end, y.plato
  from (
    select split_part(l, '|', 1)::date as f, split_part(l, '|', 2) as segundos, split_part(l, '|', 3) as entradas
    from string_to_table(v_plan, E'\n') l where l <> ''
  ) x
  cross join lateral unnest(string_to_array(x.segundos, ';') || string_to_array(x.entradas, ';')) as y(plato);

  -- 8) Ventas: UNA por día operativo (cierre del día a las 21:00 de Lima). total = suma de sus renglones.
  insert into public.ventas (restaurante_id, fecha, total, tipo, metodo_pago)
  select rest, (c.fecha + time '21:00') at time zone 'America/Lima', sum(c.cantidad * p.precio), 'mesa', 'efectivo'
  from _ventas_csv c
  join public.platos p on p.nombre = c.plato and p.restaurante_id = rest
  group by c.fecha
  order by c.fecha;

  -- Un renglón por plato del CSV; el trigger descuenta el stock por receta (el stock queda negativo
  -- hasta las compras y el ajuste de abajo; no hay restricción de stock mínimo).
  insert into public.venta_detalle (venta_id, plato_id, cantidad, precio_unitario)
  select v.id, p.id, c.cantidad, p.precio
  from _ventas_csv c
  join public.platos p on p.nombre = c.plato and p.restaurante_id = rest
  join public.ventas v on v.restaurante_id = rest and (v.fecha at time zone 'America/Lima')::date = c.fecha;
  get diagnostics n_detalle = row_count;
  select count(*) into n_esperado from _ventas_csv;
  if n_detalle <> n_esperado then
    raise exception 'Se esperaban % renglones de venta y se cargaron % (¿plato o fecha sin correspondencia?)', n_esperado, n_detalle;
  end if;

  -- El trigger registra los movimientos de venta con la fecha de la carga; se igualan a la de la venta
  -- para que el libro de movimientos cuente la misma historia que las ventas.
  update public.movimientos_inventario m set fecha = v.fecha
    from public.ventas v
   where m.venta_id = v.id and m.tipo = 'venta' and m.restaurante_id = rest;

  -- 9) Menú planificado: el del CSV (con las mismas fechas movidas) y el de los próximos 14 días.
  insert into public.menu_planificado (restaurante_id, fecha, plato_id)
  select rest, c.fecha, p.id
  from _plan_csv c
  join public.platos p on p.nombre = c.plato and p.restaurante_id = rest;
  get diagnostics n_plan = row_count;
  select count(*) into n_esperado from _plan_csv;
  if n_plan <> n_esperado then
    raise exception 'Se esperaban % filas de menú planificado y se cargaron %', n_esperado, n_plan;
  end if;

  -- Cada día operativo futuro f copia el plan de f − __CICLO__ (existe porque el historial es circular).
  insert into public.menu_planificado (restaurante_id, fecha, plato_id)
  select rest, f.dia, m.plato_id
  from (select hoy + k as dia from generate_series(1, 14) k) f
  join public.menu_planificado m on m.restaurante_id = rest and m.fecha = f.dia - __CICLO__
  where extract(isodow from f.dia) <= 6;
  get diagnostics n_plan_futuro = row_count;

  -- 10) Compras de ejemplo (a precio exacto): cubren R días. Las carnes, ayer o anteayer: como duran
  --     2 días, quedan "por vencer" (el trigger calcula vence_el con la vida útil del insumo).
  insert into public.compras (restaurante_id, insumo_id, proveedor_id, cantidad, costo_total, fecha)
  select rest, i.id, i.proveedor_id, x.cantidad, round(x.cantidad * i.costo_unitario, 2),
         ((hoy - x.dias) + time '07:30') at time zone 'America/Lima'
  from (values
__COMPRAS__
  ) x(insumo, cantidad, dias)
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest;

  -- 11) Mermas y uso propio de ejemplo
  insert into public.movimientos_inventario (restaurante_id, insumo_id, tipo, cantidad, motivo, fecha)
  select rest, i.id, x.tipo, x.c, x.motivo, ((hoy - x.dias) + time '16:00') at time zone 'America/Lima'
  from (values
__MOVIMIENTOS__
  ) x(insumo, tipo, c, motivo, dias)
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest;

  -- 12) Conteo: deja el stock actual como se quiere mostrar (4 insumos bajo su punto de reorden y el
  --     resto por encima). Es un movimiento 'ajuste', así el libro de movimientos sigue cuadrando.
  insert into public.movimientos_inventario (restaurante_id, insumo_id, tipo, cantidad, motivo)
  select rest, i.id, 'ajuste', x.stock - i.stock, 'Conteo inicial de la demo'
  from (values
__STOCK__
  ) x(insumo, stock)
  join public.insumos i on i.nombre = x.insumo and i.restaurante_id = rest
  where x.stock <> i.stock;

  -- 13) Las compras fijaron el costo de cada insumo con el último precio pagado: se devuelve al precio
  --     base de datos/caso.py (aquí la diferencia es solo el redondeo a centavos).
  update public.insumos i set costo_unitario = x.p
  from (values
__PRECIOS__
  ) x(insumo, p)
  where i.nombre = x.insumo and i.restaurante_id = rest;

  -- 14) Gastos fijos y su reparto del mes actual y los dos anteriores
  insert into public.gastos_fijos (restaurante_id, nombre, categoria, monto, dia_mes) values
__GASTOS_FIJOS__;
  perform public.generar_gastos_mes(rest, hoy);
  perform public.generar_gastos_mes(rest, (hoy - interval '1 month')::date);
  perform public.generar_gastos_mes(rest, (hoy - interval '2 months')::date);

  insert into public.notas_negocio (restaurante_id, texto, vigente_desde, vigente_hasta, origen)
  values (rest, 'El sábado hay un cumpleaños de 40 personas', hoy, hoy + 6, 'manual');

  -- 15) Resumen
  select count(*) into n_ventas from public.ventas where restaurante_id = rest;
  select count(*) into n_movs from public.movimientos_inventario where restaurante_id = rest;
  select count(*) into n_compras from public.compras where restaurante_id = rest;
  v_resumen := jsonb_build_object(
    'hoy', hoy,
    'dias_desplazados_s', s,
    'platos', (select count(*) from public.platos where restaurante_id = rest),
    'insumos', (select count(*) from public.insumos where restaurante_id = rest),
    'recetas', (select count(*) from public.recetas r join public.platos p on p.id = r.plato_id where p.restaurante_id = rest),
    'ventas', n_ventas,
    'primera_venta', (select min((fecha at time zone 'America/Lima')::date) from public.ventas where restaurante_id = rest),
    'ultima_venta', (select max((fecha at time zone 'America/Lima')::date) from public.ventas where restaurante_id = rest),
    'venta_detalle', n_detalle,
    'total_vendido', (select sum(total) from public.ventas where restaurante_id = rest),
    'menu_planificado_historial', n_plan,
    'menu_planificado_proximos_14_dias', n_plan_futuro,
    'compras', n_compras,
    'movimientos_inventario', n_movs,
    'insumos_bajo_punto_de_reorden', (select count(*) from public.insumos_por_agotarse where restaurante_id = rest),
    'insumos_por_vencer', (select count(*) from public.insumos_por_vencer where restaurante_id = rest),
    'gastos', (select count(*) from public.gastos where restaurante_id = rest));
  raise notice 'Seed demo: %', v_resumen;
  perform set_config('demo.resumen_seed', v_resumen::text, false);
end $$;

-- Resumen de lo que cargó (también sale como NOTICE).
select jsonb_pretty(current_setting('demo.resumen_seed', true)::jsonb) as resumen;

-- ---------------------------------------------------------------------
-- Para vincular una cuenta a la demo:
--  * Si el correo empieza con "demo", no hay que hacer nada: al crear el usuario en
--    Supabase → Authentication → Users → Add user (con "Auto confirm"), la migración 0003
--    lo pone solo en el "Restaurante Demo".
--  * Si el correo es otro, la 0003 ya le creó un perfil con un restaurante propio y vacío.
--    Para pasarlo a la demo se actualiza ese perfil (un insert fallaría: el perfil ya existe):
--
--   update public.perfiles p
--      set restaurante_id = r.id
--     from auth.users u, public.restaurantes r
--    where p.user_id = u.id and u.email = 'CORREO_DE_LA_CUENTA_DEMO' and r.nombre = 'Restaurante Demo';
-- ---------------------------------------------------------------------
"""


def generar_sql():
    caso = cargar_caso()
    ventas = leer_ventas()
    plan = leer_plan()
    dias, ciclo = validar(caso, ventas, plan)
    insumos = calcular_insumos(caso, ventas, dias)

    ej_hoy = date(2026, 11, 27)
    ej_s = 7 * math.ceil((ej_hoy - dias[-1]).days / 7)
    ej_ult = dias[-1] + timedelta(days=ej_s)
    reemplazos = {
        "__EJ_HOY__": ej_hoy.isoformat(),
        "__EJ_S__": str(ej_s),
        "__EJ_ULT__": ej_ult.isoformat(),
        "__EJ_RETRO__": (ej_ult - timedelta(days=ciclo)).isoformat(),
        "__N_ENTRADAS__": str(len(caso.ENTRADAS)),
        "__N_SEGUNDOS__": str(len(caso.SEGUNDOS)),
        "__PRECIO__": f"S/ {caso.PRECIO_SEGUNDO}",
        "__N_INSUMOS__": str(len(insumos)),
        "__N_DIAS__": str(len(dias)),
        "__SEMANAS__": str(ciclo // 7),
        "__PRIMER_DIA__": dias[0].isoformat(),
        "__ULTIMO_DIA__": dias[-1].isoformat(),
        "__CICLO__": str(ciclo),
        "__CSV_VENTAS__": sql_csv_ventas(ventas),
        "__CSV_PLAN__": sql_csv_plan(plan),
        "__PROVEEDORES__": sql_proveedores(insumos),
        "__INSUMOS__": sql_insumos(insumos),
        "__PLATOS__": sql_platos(caso),
        "__RECETAS__": sql_recetas(caso),
        "__COMPRAS__": sql_compras(insumos),
        "__MOVIMIENTOS__": sql_movimientos(),
        "__STOCK__": sql_stock(insumos),
        "__PRECIOS__": sql_precios(insumos),
        "__GASTOS_FIJOS__": sql_gastos_fijos(),
    }
    sql = PLANTILLA
    for clave, valor in reemplazos.items():
        sql = sql.replace(clave, valor)
    sobran = re.findall(r"__[A-Z_]+__", sql)
    assert not sobran, f"Quedaron marcadores sin reemplazar: {sobran}"
    return sql


def main():
    sql = generar_sql()
    SALIDA.write_text(sql, encoding="utf-8")
    print(f"Escrito {SALIDA.relative_to(RAIZ)} ({len(sql.encode('utf-8')) / 1024:.1f} KB, {sql.count(chr(10))} líneas)")


if __name__ == "__main__":
    main()
