"""Búsqueda en la memoria del negocio. El ranking lo hace la base (función buscar_documentos)."""

import time

from api.auth import Usuario
from api.db import rpc
from api.memoria import embeddings

MODOS = ("palabras", "vectorial", "hibrida")


def vector_consulta(texto: str) -> list[float]:
    return embeddings.cliente().consulta(texto)


def buscar(u: Usuario, texto: str, modo: str, k: int = 5, vector: list[float] | None = None) -> list[dict]:
    """Resultados ordenados del restaurante del token. 'palabras' no necesita embedding (no llama a Gemini)."""
    if modo not in MODOS:
        raise ValueError(f"Modo desconocido: {modo}")
    if modo != "palabras" and vector is None:
        vector = vector_consulta(texto)
    filas = rpc("buscar_documentos", {
        "p_restaurante": u.restaurante_id, "p_texto": texto,
        "p_embedding": vector if modo != "palabras" else None, "p_modo": modo, "p_k": k,
    })
    return filas or []


def buscar_medido(u: Usuario, texto: str, modo: str, k: int = 5, vector: list[float] | None = None) -> dict:
    """Igual que buscar() pero con el tiempo de la consulta en la base (sin contar el embedding)."""
    t0 = time.perf_counter()
    resultados = buscar(u, texto, modo, k, vector)
    return {"resultados": resultados, "ms": int((time.perf_counter() - t0) * 1000)}
