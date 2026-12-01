"""Arma los documentos de la memoria del negocio y los guarda (con su embedding) en `documentos`.

Tres tipos, todos derivados de las tablas de siempre (se pueden regenerar cuando se quiera):
  nota    una por fila de notas_negocio, con su texto tal cual.
  insumo  una ficha por insumo activo: unidad, proveedor, vida útil y en qué platos se usa.
  plato   una ficha por plato activo: categoría, precio e insumos de la receta.

Las fichas solo juntan datos de la base en texto; no calculan nada nuevo. Escribe el backend (service role).
"""

from datetime import datetime, timezone

from postgrest.types import ReturnMethod

from api import db
from api.agente.funciones import soles, texto_cantidad
from api.auth import Usuario
from api.db import leer
from api.memoria import embeddings

COMPRA = {"g": "kg", "ml": "litros", "unid": "unidades"}
LOTE_FILAS = 50  # filas por upsert: cada una lleva 768 números


TITULO_MAX = 48  # caracteres del título de una nota (el comienzo del texto)


def texto_a_vectorizar(doc: dict) -> str:
    # En una nota el título es solo el comienzo del texto: repetirlo no le agrega significado.
    if doc["tipo"] == "nota" or not doc.get("titulo"):
        return doc["texto"]
    return f"{doc['titulo']}\n{doc['texto']}"


def titulo_nota(texto: str) -> str:
    """El comienzo de la nota, cortado en una palabra: así la lista se puede leer de un vistazo."""
    texto = " ".join(texto.split())
    if len(texto) <= TITULO_MAX:
        return texto.rstrip(".")
    corte = texto[:TITULO_MAX].rsplit(" ", 1)[0]
    return corte.rstrip(",;:.") + "…"


def fecha_nota(nota: dict) -> str | None:
    """Cuándo se anotó (para mostrarla y citarla): la fecha de la nota, no la del indexado."""
    valor = nota.get("created_at") or nota.get("vigente_desde")
    if not valor:
        return None
    try:
        return datetime.fromisoformat(str(valor).replace("Z", "+00:00")).isoformat()
    except ValueError:
        return None


def doc_nota(nota: dict) -> dict:
    texto = nota["texto"].strip()
    doc = {"tipo": "nota", "ref_id": nota["id"], "titulo": titulo_nota(texto), "texto": texto}
    fecha = fecha_nota(nota)
    if fecha:
        doc["creado_at"] = fecha
    return doc


def doc_insumo(i: dict, proveedor: dict | None, platos_que_lo_usan: list[str]) -> dict:
    partes = [f"Insumo: {i['nombre']}."]
    if not i.get("en_recetas", True):
        partes.append("Es de uso general (no va en recetas ni lleva stock).")
    partes.append(f"Se compra en {COMPRA.get(i['unidad'], i['unidad'])}.")
    if proveedor:
        p = f"Proveedor: {proveedor['nombre']}"
        if proveedor.get("dias_entrega"):
            p += f", entrega {proveedor['dias_entrega']}"
        if proveedor.get("telefono"):
            p += f", teléfono {proveedor['telefono']}"
        partes.append(p + ".")
        if proveedor.get("notas"):
            partes.append(f"Sobre el proveedor: {proveedor['notas']}.")
    if i.get("vida_util_dias"):
        partes.append(f"Dura {i['vida_util_dias']} días después de comprarlo.")
    if platos_que_lo_usan:
        partes.append("Se usa en: " + ", ".join(sorted(platos_que_lo_usan)) + ".")
    return {"tipo": "insumo", "ref_id": i["id"], "titulo": i["nombre"], "texto": " ".join(partes)}


def doc_plato(p: dict, receta: list[tuple[str, float, str]]) -> dict:
    partes = [f"Plato: {p['nombre']}.", f"Categoría: {p['categoria']}.", f"Precio: {soles(p['precio'])}."]
    if receta:
        partes.append("Lleva: " + ", ".join(f"{n} ({texto_cantidad(c, u)})" for n, c, u in sorted(receta)) + ".")
    return {"tipo": "plato", "ref_id": p["id"], "titulo": p["nombre"], "texto": " ".join(partes)}


def armar_documentos(u: Usuario) -> list[dict]:
    """Todos los documentos del restaurante del token, sin embeddings todavía."""
    notas = leer(u, "notas_negocio", "id,texto,vigente_desde,created_at").order("id").execute().data
    insumos = leer(u, "insumos", "id,nombre,unidad,vida_util_dias,en_recetas,proveedor_id,activo").eq("activo", True).execute().data
    proveedores = {p["id"]: p for p in leer(u, "proveedores", "id,nombre,telefono,dias_entrega,notas").execute().data}
    platos = leer(u, "platos", "id,nombre,categoria,precio,activo").eq("activo", True).execute().data

    # recetas no tiene restaurante_id: se filtra por los platos del restaurante.
    por_id_plato = {p["id"]: p for p in platos}
    por_id_insumo = {i["id"]: i for i in insumos}
    recetas = []
    if por_id_plato:
        recetas = (db.cliente().table("recetas").select("plato_id,insumo_id,cantidad")
                   .in_("plato_id", list(por_id_plato)).execute().data)
    usa: dict = {}
    lleva: dict = {}
    for r in recetas:
        p, i = por_id_plato.get(r["plato_id"]), por_id_insumo.get(r["insumo_id"])
        if p and i:
            usa.setdefault(i["id"], []).append(p["nombre"])
            lleva.setdefault(p["id"], []).append((i["nombre"], float(r["cantidad"]), i["unidad"]))

    docs = [doc_nota(n) for n in notas if (n.get("texto") or "").strip()]
    docs += [doc_insumo(i, proveedores.get(i.get("proveedor_id")), usa.get(i["id"], [])) for i in insumos]
    docs += [doc_plato(p, lleva.get(p["id"], [])) for p in platos]
    return docs


def con_embeddings(docs: list[dict], tolerante: bool = False) -> list[dict]:
    """Agrega el embedding a cada documento. tolerante=True: si Gemini falla se guarda sin vector
    (la búsqueda por palabras igual lo encuentra y el próximo reindexado lo completa)."""
    try:
        vectores = embeddings.cliente().documentos([texto_a_vectorizar(d) for d in docs])
    except Exception:  # noqa: BLE001
        if not tolerante:
            raise
        vectores = [None] * len(docs)
    return [{**d, "embedding": v} for d, v in zip(docs, vectores)]


def guardar(u: Usuario, docs: list[dict], devolver: bool = False) -> list[dict]:
    """Upsert por (restaurante, tipo, ref_id). El restaurante sale del token, nunca del documento."""
    # PostgREST pide las mismas columnas en todo el lote: las fichas toman la hora del indexado
    # y las notas conservan la fecha en que se anotaron.
    ahora = datetime.now(timezone.utc).isoformat()
    filas = [{"creado_at": ahora, **d, "restaurante_id": u.restaurante_id} for d in docs]
    devueltas = []
    for i in range(0, len(filas), LOTE_FILAS):
        q = db.cliente().table("documentos").upsert(
            filas[i:i + LOTE_FILAS], on_conflict="restaurante_id,tipo,ref_id",
            returning=ReturnMethod.representation if devolver else ReturnMethod.minimal)
        devueltas += q.execute().data or []
    return [publico(f) for f in devueltas]


def publico(fila: dict) -> dict:
    """Lo que ve el frontend: sin embedding ni tsv."""
    return {k: fila.get(k) for k in ("id", "tipo", "ref_id", "titulo", "texto", "creado_at")}


def reindexar(u: Usuario) -> int:
    docs = con_embeddings(armar_documentos(u))
    guardar(u, docs)
    # Se borran los documentos cuyo origen ya no existe (insumo desactivado, nota borrada...).
    vigentes = {(d["tipo"], d["ref_id"]) for d in docs}
    sobran = [f["id"] for f in leer(u, "documentos", "id,tipo,ref_id").execute().data
              if (f["tipo"], f["ref_id"]) not in vigentes]
    if sobran:
        db.cliente().table("documentos").delete().eq("restaurante_id", u.restaurante_id).in_("id", sobran).execute()
    return len(docs)


def indexar_nota(u: Usuario, nota_id: int, texto: str, creado_at: str | None = None) -> dict:
    """Indexa una nota recién guardada. Si Gemini falla, queda solo para la búsqueda por palabras."""
    doc = doc_nota({"id": nota_id, "texto": texto, "created_at": creado_at or db.hoy_lima().isoformat()})
    filas = guardar(u, con_embeddings([doc], tolerante=True), devolver=True)
    return filas[0] if filas else doc
