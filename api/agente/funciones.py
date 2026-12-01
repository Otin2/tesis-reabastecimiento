"""Funciones que el modelo puede elegir. Todas reciben el usuario del token (su restaurante), nunca del modelo.

Lectura: devuelven datos ya calculados por las vistas SQL o por el motor; el modelo solo los redacta.
Escritura: solo PROPONEN. Guardan una fila en acciones_pendientes y devuelven {accion: {id, tipo, resumen}};
la venta, compra, merma o nota recién se guarda cuando la dueña confirma (función SQL confirmar_accion).
"""

import difflib
import unicodedata
import uuid
from datetime import timedelta

from api import db
from api.auth import Usuario
from api.db import insertar, leer

# ---------- Declaraciones para Gemini (nombres exactos: el banco de consultas los evalúa) ----------

PERIODOS = ["hoy", "ayer", "semana", "mes"]
UNIDADES = ["kg", "g", "L", "ml", "unid"]

DECLARACIONES = [
    {
        "name": "consultar_stock",
        "description": "Cuánto queda de un insumo (stock actual). NO usar para cuánto comprar.",
        "parameters": {
            "type": "OBJECT",
            "properties": {"insumo": {"type": "STRING", "description": "Nombre del insumo, por ejemplo 'pollo' o 'arroz'."}},
            "required": ["insumo"],
        },
    },
    {
        "name": "insumos_por_agotarse",
        "description": "Qué insumos están bajos, críticos o por acabarse (alertas de stock).",
    },
    {
        "name": "ventas_por_plato",
        "description": "Cuánto se vendió, qué plato sale más o menos, cuántos menús salieron, cuánto se facturó.",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "periodo": {"type": "STRING", "enum": PERIODOS, "description": "hoy, ayer, semana (de lunes a hoy) o mes."},
                "plato": {"type": "STRING", "description": "Opcional: un plato en particular."},
            },
            "required": ["periodo"],
        },
    },
    {
        "name": "margen_por_plato",
        "description": "Costo, ganancia o margen de un plato, o de todos los platos.",
        "parameters": {
            "type": "OBJECT",
            "properties": {"plato": {"type": "STRING", "description": "Opcional: el plato. Sin plato = todos."}},
        },
    },
    {
        "name": "pedido_sugerido",
        "description": "Qué o cuánto comprar, pedir o reponer; lista de compras; costo del pedido.",
    },
    {
        "name": "buscar_en_memoria",
        "description": (
            "Buscar en lo que la dueña ANOTÓ del negocio y en las fichas de insumos y platos: proveedores "
            "(el pollero, la bodega, quién trae qué y cuándo), cómo se guarda o conserva un insumo, quejas o "
            "pedidos de clientes, eventos, feriados, partidos, cómo afectó el clima al negocio. Para preguntas "
            "como '¿qué anoté del pollero?' o '¿cómo se guarda el culantro?'. "
            "NO usar para stock, ventas, costos, márgenes ni cuánto comprar."
        ),
        "parameters": {
            "type": "OBJECT",
            "properties": {"consulta": {"type": "STRING", "description": "Lo que se busca, en palabras de la dueña."}},
            "required": ["consulta"],
        },
    },
    {
        "name": "fuera_de_tema",
        "description": (
            "Cualquier consulta que no sea del inventario, ventas, costos, compras o de lo anotado del restaurante "
            "(cómo cocinar un plato, el clima o noticias de hoy, chistes, política, deportes, traducciones, etc.)."
        ),
    },
    {
        "name": "proponer_ventas_dia",
        "description": "Registrar las ventas del día: cuántos platos se vendieron de cada uno (la dueña confirma).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "items": {
                    "type": "ARRAY",
                    "items": {
                        "type": "OBJECT",
                        "properties": {"plato": {"type": "STRING"}, "cantidad": {"type": "INTEGER"}},
                        "required": ["plato", "cantidad"],
                    },
                }
            },
            "required": ["items"],
        },
    },
    {
        "name": "proponer_compra",
        "description": "Registrar una compra de un insumo con lo que se pagó en total (la dueña confirma).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "insumo": {"type": "STRING"},
                "cantidad": {"type": "NUMBER", "description": "Cantidad tal como la dijo la dueña."},
                "unidad": {"type": "STRING", "enum": UNIDADES},
                "costo_total": {"type": "NUMBER", "description": "Soles pagados en total por esa cantidad."},
            },
            "required": ["insumo", "cantidad", "unidad", "costo_total"],
        },
    },
    {
        "name": "proponer_merma",
        "description": "Registrar algo que se malogró, se perdió o se usó para el personal (la dueña confirma).",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "insumo": {"type": "STRING"},
                "cantidad": {"type": "NUMBER"},
                "unidad": {"type": "STRING", "enum": UNIDADES},
                "uso_propio": {"type": "BOOLEAN", "description": "true si fue para el personal (no se malogró)."},
                "motivo": {"type": "STRING"},
            },
            "required": ["insumo", "cantidad", "unidad"],
        },
    },
    {
        "name": "proponer_nota",
        "description": "Anotar algo del negocio que el sistema no sabe: un evento, un feriado, un proveedor que no viene.",
        "parameters": {
            "type": "OBJECT",
            "properties": {"texto": {"type": "STRING"}},
            "required": ["texto"],
        },
    },
]

ESCRITURA = {"proponer_ventas_dia", "proponer_compra", "proponer_merma", "proponer_nota"}


# ---------- Ayudas ----------

def normalizar(texto: str) -> str:
    """Minúsculas y sin tildes: 'Ají' → 'aji'."""
    t = unicodedata.normalize("NFKD", str(texto or "")).encode("ascii", "ignore").decode()
    return " ".join(t.lower().split())


def buscar(nombre: str, filas: list[dict], campo: str = "nombre") -> dict | None:
    """Búsqueda aproximada: igual, luego 'papa' dentro de 'Papa amarilla', luego por parecido."""
    n = normalizar(nombre)
    if not n:
        return None
    por_nombre = {normalizar(f[campo]): f for f in filas}
    if n in por_nombre:
        return por_nombre[n]
    # Plurales simples: "lomos" → "lomo", "pollos" → "pollo".
    raiz = n[:-2] if n.endswith("es") and len(n) > 4 else n[:-1] if n.endswith("s") and len(n) > 3 else n
    contiene = [f for k, f in por_nombre.items() if k.startswith(raiz) or f" {raiz}" in f" {k}"]
    if contiene:
        return min(contiene, key=lambda f: len(f[campo]))
    # Al revés: "cebolla roja" cuando el insumo se llama "Cebolla".
    dentro = [k for k in por_nombre if n.startswith(k + " ")]
    if dentro:
        return por_nombre[max(dentro, key=len)]
    parecido = difflib.get_close_matches(n, list(por_nombre), n=1, cutoff=0.75)
    return por_nombre[parecido[0]] if parecido else None


FACTOR = {"kg": ("g", 1000), "g": ("g", 1), "L": ("ml", 1000), "l": ("ml", 1000), "ml": ("ml", 1), "unid": ("unid", 1)}


def a_unidad_base(cantidad: float, unidad: str, unidad_insumo: str) -> float | None:
    """kg → g, L → ml. None si la unidad no corresponde al insumo (p. ej. litros de pollo)."""
    base, factor = FACTOR.get(unidad, (None, 0))
    return float(cantidad) * factor if base == unidad_insumo else None


def texto_cantidad(valor, unidad: str) -> str | None:
    """Cantidad en unidad base → texto para mostrar: 3500 g → '3.5 kg'."""
    if valor is None:
        return None
    v = float(valor)
    if unidad in ("g", "ml") and abs(v) >= 1000:
        return f"{round(v / 1000, 2):g} {'kg' if unidad == 'g' else 'L'}"
    return f"{round(v, 2):g} {unidad}"


def soles(x) -> str:
    return f"S/ {float(x or 0):.2f}"


def insumos(u: Usuario) -> list[dict]:
    cols = "id,nombre,unidad,stock,punto_reorden,nivel,dias_restantes,en_recetas,costo_unitario"
    return leer(u, "insumos_resumen", cols).eq("activo", True).execute().data


def platos(u: Usuario, solo_activos: bool = False) -> list[dict]:
    q = leer(u, "platos", "id,nombre,categoria,precio,activo")
    return (q.eq("activo", True) if solo_activos else q).execute().data


def no_encontrado(tipo: str, nombre: str, filas: list[dict]) -> dict:
    return {"encontrado": False, "buscado": nombre, "mensaje": f"No encontré {tipo} '{nombre}'.",
            "opciones": sorted(f["nombre"] for f in filas)[:15]}


# ---------- Lectura ----------

def consultar_stock(u: Usuario, insumo: str = "") -> dict:
    filas = insumos(u)
    i = buscar(insumo, filas)
    if not i:
        return no_encontrado("el insumo", insumo, filas)
    if not i["en_recetas"]:
        return {"encontrado": True, "insumo": i["nombre"], "lleva_stock": False,
                "mensaje": "Es un insumo de uso general: no se le lleva stock."}
    return {
        "encontrado": True, "insumo": i["nombre"],
        "stock_texto": texto_cantidad(i["stock"], i["unidad"]),
        "aviso_cuando_quede_texto": texto_cantidad(i["punto_reorden"], i["unidad"]),
        "nivel": i["nivel"] or "Normal",
        "alcanza_dias": i["dias_restantes"],
    }


def insumos_por_agotarse(u: Usuario) -> dict:
    bajos = [i for i in insumos(u) if i["nivel"]]
    bajos.sort(key=lambda i: (i["nivel"] != "Crítico", i["nombre"]))
    return {
        "cantidad": len(bajos),
        "insumos": [{"insumo": i["nombre"], "nivel": i["nivel"], "stock_texto": texto_cantidad(i["stock"], i["unidad"]),
                     "alcanza_dias": i["dias_restantes"]} for i in bajos],
    }


def rango(periodo: str):
    hoy = db.hoy_lima()
    if periodo == "ayer":
        return hoy - timedelta(days=1), hoy - timedelta(days=1)
    if periodo == "semana":
        return hoy - timedelta(days=hoy.weekday()), hoy
    if periodo == "mes":
        return hoy.replace(day=1), hoy
    return hoy, hoy


def ventas_por_plato(u: Usuario, periodo: str = "hoy", plato: str = "") -> dict:
    periodo = periodo if periodo in PERIODOS else "hoy"
    ini, fin = rango(periodo)
    nombres = {p["id"]: p for p in platos(u)}
    filas = (leer(u, "ventas_por_plato_dia", "plato_id,dia,cantidad,ventas")
             .gte("dia", ini.isoformat()).lte("dia", fin.isoformat()).execute().data)
    por_plato: dict = {}
    for f in filas:
        d = por_plato.setdefault(f["plato_id"], {"cantidad": 0, "ventas": 0.0})
        d["cantidad"] += int(f["cantidad"])
        d["ventas"] += float(f["ventas"])
    lista = sorted(
        ({"plato": nombres[k]["nombre"], "categoria": nombres[k]["categoria"], "cantidad": v["cantidad"],
          "ventas_texto": soles(v["ventas"])} for k, v in por_plato.items() if k in nombres),
        key=lambda x: (-x["cantidad"], x["plato"]),
    )
    res = {
        "periodo": periodo, "desde": ini.isoformat(), "hasta": fin.isoformat(),
        "total_texto": soles(sum(v["ventas"] for v in por_plato.values())),
        "platos_vendidos": sum(v["cantidad"] for v in por_plato.values()),
        # Cada menú lleva un segundo: los menús vendidos son los segundos vendidos.
        "menus_vendidos": sum(x["cantidad"] for x in lista if x["categoria"] == "Segundo"),
        "por_plato": lista,
    }
    if lista:
        res["mas_vendido"], res["menos_vendido"] = lista[0]["plato"], lista[-1]["plato"]
    if plato:
        p = buscar(plato, list(nombres.values()))
        if not p:
            return {**no_encontrado("el plato", plato, list(nombres.values())), "periodo": periodo}
        res["plato"] = next((x for x in lista if x["plato"] == p["nombre"]),
                            {"plato": p["nombre"], "cantidad": 0, "ventas_texto": soles(0)})
    return res


def margen_por_plato(u: Usuario, plato: str = "") -> dict:
    filas = leer(u, "margen_por_plato", "nombre,categoria,precio,costo,ganancia,margen_pct").eq("activo", True).execute().data

    def fila(m):
        return {"plato": m["nombre"], "precio_texto": soles(m["precio"]), "costo_texto": soles(m["costo"]),
                "ganancia_texto": soles(m["ganancia"]), "margen_pct": m["margen_pct"]}

    if plato:
        m = buscar(plato, filas)
        return fila(m) | {"encontrado": True} if m else no_encontrado("el plato", plato, filas)
    con_precio = sorted((m for m in filas if m["margen_pct"] is not None), key=lambda m: -float(m["margen_pct"]))
    return {
        "platos": [fila(m) for m in con_precio],
        "mayor_margen": con_precio[0]["nombre"] if con_precio else None,
        "menor_margen": con_precio[-1]["nombre"] if con_precio else None,
        "nota": "Las entradas tienen precio 0 porque van incluidas en el menú: su costo se suma al del menú.",
    }


def pedido_sugerido(u: Usuario) -> dict:
    from api.rutas.lista import armar_lista  # import diferido: evita un ciclo de imports

    lista = armar_lista(u)
    return {
        "fecha": lista["fecha"], "costo_total_texto": soles(lista["costo_total"]), "metodo": lista.get("metodo", "regla"),
        "lineas": [{"insumo": l["nombre"], "comprar_texto": texto_cantidad(l["cantidad"], l["unidad"]),
                    "costo_texto": soles(l["costo_estimado"]), "nivel": l.get("nivel")} for l in lista["lineas"]],
    }


# ---------- Escritura (solo propone) ----------

def proponer(u: Usuario, tipo: str, payload: dict, resumen: str) -> dict:
    accion_id = str(uuid.uuid4())
    insertar(u, "acciones_pendientes",
             {"id": accion_id, "user_id": u.user_id, "tipo": tipo, "payload": payload, "resumen": resumen})
    return {"accion": {"id": accion_id, "tipo": tipo, "resumen": resumen}}


def proponer_ventas_dia(u: Usuario, items: list | None = None) -> dict:
    activos = platos(u, solo_activos=True)
    elegidos, faltan = {}, []
    for it in items or []:
        p = buscar(it.get("plato", ""), activos)
        cant = int(it.get("cantidad") or 0)
        if not p or cant <= 0:
            faltan.append(it.get("plato", "?"))
            continue
        elegidos[p["id"]] = (p, elegidos.get(p["id"], (p, 0))[1] + cant)
    if faltan or not elegidos:
        return {"mensaje": f"No reconocí: {', '.join(faltan) or 'ningún plato'}. ¿Puedes escribir el nombre como aparece en el menú?",
                "opciones": sorted(p["nombre"] for p in activos)}
    total = sum(float(p["precio"]) * c for p, c in elegidos.values())
    resumen = "Ventas del día: " + ", ".join(f"{c} × {p['nombre']}" for p, c in elegidos.values()) + f" · {soles(total)}"
    items_ok = [{"plato_id": pid, "cantidad": c} for pid, (_, c) in elegidos.items()]
    return proponer(u, "venta", {"items": items_ok}, resumen)


def _insumo_y_cantidad(u: Usuario, insumo: str, cantidad, unidad: str):
    filas = [i for i in insumos(u) if i["en_recetas"]]
    i = buscar(insumo, filas)
    if not i:
        return None, None, {"mensaje": f"No encontré el insumo '{insumo}'.", "opciones": sorted(f["nombre"] for f in filas)}
    base = a_unidad_base(cantidad or 0, unidad, i["unidad"])
    if not base or base <= 0:
        return None, None, {"mensaje": f"No entendí la cantidad de {i['nombre']}: dímela en {'kg' if i['unidad'] == 'g' else 'L' if i['unidad'] == 'ml' else 'unidades'}."}
    return i, base, None


def proponer_compra(u: Usuario, insumo: str = "", cantidad=0, unidad: str = "kg", costo_total=None) -> dict:
    i, base, error = _insumo_y_cantidad(u, insumo, cantidad, unidad)
    if error:
        return error
    if costo_total is None or float(costo_total) < 0:
        return {"mensaje": "¿Cuánto pagaste en total por eso?"}
    resumen = f"Compra: {texto_cantidad(base, i['unidad'])} de {i['nombre']} · {soles(costo_total)}"
    lineas = [{"insumo_id": i["id"], "cantidad": base, "costo_total": round(float(costo_total), 2)}]
    return proponer(u, "compra", {"lineas": lineas}, resumen)


def proponer_merma(u: Usuario, insumo: str = "", cantidad=0, unidad: str = "kg", uso_propio: bool = False, motivo: str = "") -> dict:
    i, base, error = _insumo_y_cantidad(u, insumo, cantidad, unidad)
    if error:
        return error
    tipo = "consumo_propio" if uso_propio else "merma"
    resumen = f"{'Uso propio' if uso_propio else 'Merma'}: {texto_cantidad(base, i['unidad'])} de {i['nombre']}"
    return proponer(u, tipo, {"insumo_id": i["id"], "tipo": tipo, "cantidad": base, "motivo": motivo or None}, resumen)


def proponer_nota(u: Usuario, texto: str = "") -> dict:
    texto = (texto or "").strip()
    if not texto:
        return {"mensaje": "¿Qué quieres que anote?"}
    return proponer(u, "nota", {"texto": texto[:500]}, f"Nota: {texto[:500]}")


def buscar_en_memoria(u: Usuario, consulta: str = "") -> dict:
    """Fragmentos de la memoria del negocio (búsqueda vectorial). Son texto anotado, no cifras calculadas.
    Vectorial y no híbrida: en la evaluación (docs/evidencia/resumen_memoria.txt) la mezcla con la búsqueda
    por palabras le restaba precisión (Hit@1 0.96 vectorial frente a 0.61 híbrida)."""
    from api.memoria import buscar as memoria  # import diferido: la memoria importa ayudas de este módulo

    consulta = (consulta or "").strip()[:300]
    if not consulta:
        return {"consulta": "", "cantidad": 0, "fragmentos": []}
    try:
        filas, modo = memoria.buscar(u, consulta, "vectorial", k=4), "vectorial"
    except Exception:  # noqa: BLE001  (si falla el embedding, al menos la búsqueda por palabras)
        filas, modo = memoria.buscar(u, consulta, "palabras", k=4), "palabras"
    return {
        "consulta": consulta, "modo": modo, "cantidad": len(filas),
        "fragmentos": [{"n": n, "tipo": f["tipo"], "titulo": f.get("titulo"), "texto": f["texto"],
                        **({"anotado_el": str(f["creado_at"])[:10]} if f["tipo"] == "nota" and f.get("creado_at") else {})}
                       for n, f in enumerate(filas, 1)],
    }


LECTURA = {
    "consultar_stock": consultar_stock,
    "insumos_por_agotarse": insumos_por_agotarse,
    "ventas_por_plato": ventas_por_plato,
    "margen_por_plato": margen_por_plato,
    "pedido_sugerido": pedido_sugerido,
    "buscar_en_memoria": buscar_en_memoria,
}
PROPUESTAS = {
    "proponer_ventas_dia": proponer_ventas_dia,
    "proponer_compra": proponer_compra,
    "proponer_merma": proponer_merma,
    "proponer_nota": proponer_nota,
}
