"""Memoria del negocio: búsqueda por palabras, vectorial e híbrida sobre notas y fichas (pgvector)."""

import time
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel, Field

from api.auth import Usuario, usuario_actual
from api.db import insertar, leer
from api.memoria import buscar as B
from api.memoria import indexar

router = APIRouter(prefix="/api/memoria")

Modo = Literal["palabras", "vectorial", "hibrida"]


class Busqueda(BaseModel):
    texto: str = Field(min_length=1, max_length=300)
    modo: Modo = "vectorial"  # la que mejor resultó en la evaluación
    k: int = Field(default=5, ge=1, le=10)


class Comparacion(BaseModel):
    texto: str = Field(min_length=1, max_length=300)


class NotaNueva(BaseModel):
    texto: str = Field(min_length=3, max_length=500)


def vector_o_503(texto: str) -> list[float]:
    # Sin Gemini no hay búsqueda vectorial; la de palabras sigue funcionando.
    try:
        return B.vector_consulta(texto)
    except Exception:  # noqa: BLE001
        raise HTTPException(503, "No se pudo calcular el embedding de la consulta. Prueba el modo 'palabras'.")


@router.post("/buscar")
def buscar(b: Busqueda, u: Usuario = Depends(usuario_actual)):
    t0 = time.perf_counter()
    texto = b.texto.strip()
    vector = vector_o_503(texto) if b.modo != "palabras" else None
    resultados = B.buscar(u, texto, b.modo, b.k, vector)
    return {"modo": b.modo, "resultados": resultados, "ms": int((time.perf_counter() - t0) * 1000)}


@router.post("/comparar")
def comparar(c: Comparacion, u: Usuario = Depends(usuario_actual)):
    # Un solo embedding de la consulta para los tres modos: la comparación es justa y cuesta una llamada.
    texto = c.texto.strip()
    vector = vector_o_503(texto)
    return {"texto": texto, **{m: B.buscar_medido(u, texto, m, 5, vector) for m in B.MODOS}}


@router.get("/documentos")
def documentos(u: Usuario = Depends(usuario_actual)):
    filas = leer(u, "documentos", "id,tipo,titulo,texto,creado_at").order("id").execute().data
    por_tipo = {t: sum(1 for f in filas if f["tipo"] == t) for t in ("nota", "insumo", "plato")}
    return {"total": len(filas), "por_tipo": por_tipo, "documentos": filas}


@router.post("/notas")
def nueva_nota(n: NotaNueva, u: Usuario = Depends(usuario_actual)):
    texto = n.texto.strip()
    if len(texto) < 3:
        raise HTTPException(422, "La nota es muy corta")
    nota = insertar(u, "notas_negocio", {"texto": texto, "origen": "manual", "creado_por": u.user_id})[0]
    documento = indexar.indexar_nota(u, nota["id"], texto, nota.get("created_at"))
    return {"ok": True, "documento": documento}


@router.post("/reindexar")
def reindexar(u: Usuario = Depends(usuario_actual)):
    try:
        total = indexar.reindexar(u)
    except Exception:  # noqa: BLE001
        raise HTTPException(503, "No se pudo reindexar ahora. Intenta de nuevo en un momento.")
    return {"ok": True, "total": total}
