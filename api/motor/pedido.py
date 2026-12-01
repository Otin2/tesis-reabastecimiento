"""Pedido sugerido por el motor: menús pronosticados × menú planificado × recetas, más stock de seguridad.

Todo es determinista y en unidad base (g, ml, unid). Si no hay datos suficientes devuelve None y la
lista de compras usa la regla de la vista lista_compras_sugerida.
"""

import math
from datetime import timedelta

import numpy as np

from api import db
from api.auth import Usuario
from api.db import en_paralelo, leer, leer_todo
from api.motor import pronostico
from api.motor.pronostico import dias_operativos, fecha

MIN_DIAS_CON_VENTAS = 24  # menos que esto: no se confía en el pronóstico
VENTANA_RESIDUOS = 24  # días operativos para medir el error del modelo
GRUPOS = ("Entrada", "Segundo")  # cada menú lleva 1 entrada y 1 segundo


def participaciones(cat: dict, ventas: dict, plan: dict) -> dict:
    """Participación histórica de cada entrada/segundo dentro de su categoría.

    ventas: {(día, plato): cantidad}; plan: {día: {platos}}; cat: {plato: categoría}.
    = ventas del plato / ventas de su categoría, en los días que se ofreció (estaba planificado ese día,
    o se vendió si ese día no hay plan). Sin historia: None.
    """
    vendidos_dia: dict = {}
    total_cat: dict = {}
    for (d, p), c in ventas.items():
        if cat.get(p) in GRUPOS:
            vendidos_dia.setdefault(d, set()).add(p)
            total_cat[(d, cat[p])] = total_cat.get((d, cat[p]), 0.0) + c
    num: dict = {}
    den: dict = {}
    for d, vendidos in vendidos_dia.items():
        for p in plan.get(d, vendidos):
            if cat.get(p) in GRUPOS:
                num[p] = num.get(p, 0.0) + ventas.get((d, p), 0.0)
                den[p] = den.get(p, 0.0) + total_cat.get((d, cat[p]), 0.0)
    return {p: (num[p] / den[p] if den.get(p, 0) > 0 else None) for p in cat if cat[p] in GRUPOS}


def repartir(platos, cat: dict, part: dict) -> dict:
    """Participación de cada plato ofrecido ese día, normalizada dentro de entradas y dentro de segundos.

    Un plato sin historia recibe el promedio de los demás de su grupo (si nadie tiene, partes iguales).
    """
    salida: dict = {}
    for grupo in GRUPOS:
        ps = sorted(p for p in platos if cat.get(p) == grupo)
        if not ps:
            continue
        conocidos = [part[p] for p in ps if part.get(p) is not None]
        promedio = sum(conocidos) / len(conocidos) if conocidos else 1.0
        w = {p: part[p] if part.get(p) is not None else promedio for p in ps}
        total = sum(w.values())
        if total <= 0:
            w, total = {p: 1.0 for p in ps}, float(len(ps))
        salida.update({p: w[p] / total for p in ps})
    return salida


def _compuesto(reparto: dict, recetas: dict, insumo_id) -> float:
    """Cantidad del insumo que lleva UN menú con ese reparto de platos."""
    return sum(s * recetas.get(p, {}).get(insumo_id, 0.0) for p, s in reparto.items())


def calcular_pedido(u: Usuario) -> dict | None:
    platos = leer(u, "platos", "id,categoria").execute().data
    cat = {p["id"]: p["categoria"] for p in platos}
    segundos = {i for i, c in cat.items() if c == "Segundo"}
    if not segundos:
        return None

    # Todo lo demás se pide a la vez (antes eran ~9 consultas seguidas, ~5 s).
    ventas_filas, insumos, filas_param, filas_plan, filas_recetas, filas_consumo = en_paralelo(
        lambda: leer_todo(lambda: leer(u, "ventas_por_plato_dia", "plato_id,dia,cantidad").order("dia").order("plato_id")),
        lambda: leer(u, "insumos_resumen", "id,nombre,unidad,stock,presentacion_compra,costo_unitario,en_recetas,activo,nivel,dias_restantes").execute().data,
        lambda: leer(u, "insumos", "id,cada_dias,z").execute().data,
        lambda: leer_todo(lambda: leer(u, "menu_planificado", "fecha,plato_id").order("fecha").order("plato_id")),
        lambda: db.cliente().table("recetas").select("plato_id,insumo_id,cantidad").in_("plato_id", list(cat)).execute().data,
        lambda: leer_todo(lambda: leer(u, "consumo_diario_insumo", "insumo_id,dia,consumo").order("dia").order("insumo_id")),
    )
    dias_con_ventas = {fecha(f["dia"]) for f in ventas_filas}
    if len(dias_con_ventas) < MIN_DIAS_CON_VENTAS:
        return None
    dias, valores = pronostico.serie_menus(ventas_filas, segundos)
    if not dias:
        return None

    insumos = [i for i in insumos if i["activo"] and i["en_recetas"]]
    parametros = {i["id"]: i for i in filas_param}

    # Horizonte: las ventas se registran al cierre; si hoy ya tiene, se empieza mañana.
    hoy = db.hoy_lima()
    inicio = hoy + timedelta(days=1) if hoy in dias_con_ventas else hoy
    maximo = max((int(parametros.get(i["id"], {}).get("cada_dias") or 6) for i in insumos), default=6)
    horizonte = dias_operativos(inicio, maximo)

    plan: dict = {}
    for f in filas_plan:
        if f["plato_id"] in cat:
            plan.setdefault(fecha(f["fecha"]), set()).add(f["plato_id"])
    if not any(plan.get(d) for d in horizonte):
        return None

    ventas = {(fecha(f["dia"]), f["plato_id"]): float(f["cantidad"] or 0) for f in ventas_filas}
    vendidos_dia: dict = {}
    for d, p in ventas:
        vendidos_dia.setdefault(d, set()).add(p)
    part = participaciones(cat, ventas, plan)

    recetas: dict = {}
    if platos:
        for r in filas_recetas:
            recetas.setdefault(r["plato_id"], {})[r["insumo_id"]] = float(r["cantidad"])

    reparto_cache: dict = {}

    def reparto(d):
        if d not in reparto_cache:
            reparto_cache[d] = repartir(plan.get(d, vendidos_dia.get(d, set())), cat, part)
        return reparto_cache[d]

    futuros, ajustados = pronostico.proyectar(dias, valores, horizonte)
    reales = {
        (f["insumo_id"], fecha(f["dia"])): float(f["consumo"] or 0)
        for f in filas_consumo
    }
    ventana = list(zip(dias, ajustados))[-VENTANA_RESIDUOS:]

    lineas = []
    for i in insumos:
        par = parametros.get(i["id"], {})
        cada = int(par.get("cada_dias") or 6)
        z = float(par["z"]) if par.get("z") is not None else 1.65
        consumo = sum(futuros[d] * _compuesto(reparto(d), recetas, i["id"]) for d in horizonte[:cada])
        if consumo <= 0:
            continue  # no aparece en ningún plato planificado del horizonte
        residuos = [reales.get((i["id"], d), 0.0) - ajuste * _compuesto(reparto(d), recetas, i["id"]) for d, ajuste in ventana]
        ss = z * float(np.std(residuos, ddof=1)) * math.sqrt(cada) if len(residuos) >= 2 else 0.0
        stock = float(i["stock"] or 0)
        faltante = consumo + ss - stock
        if faltante <= 0:
            continue
        presentacion = float(i["presentacion_compra"] or 1)
        cantidad = math.ceil(round(faltante / presentacion, 9)) * presentacion
        costo = float(i["costo_unitario"] or 0)
        lineas.append(
            {
                "insumo_id": i["id"], "nombre": i["nombre"], "unidad": i["unidad"], "nivel": i["nivel"],
                "stock": i["stock"], "dias_restantes": i["dias_restantes"], "cantidad": cantidad,
                "presentacion_compra": i["presentacion_compra"], "costo_unitario": i["costo_unitario"],
                "costo_estimado": round(cantidad * costo, 2),
            }
        )
    lineas.sort(key=lambda l: l["nombre"])
    return {"inicio": inicio.isoformat(), "lineas": lineas}
