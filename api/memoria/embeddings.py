"""Embeddings con Gemini (google-genai). El modelo vectoriza textos; nunca decide ni calcula cifras.

Modelo por GEMINI_EMBED_MODEL (por defecto gemini-embedding-001), recortado a 768 dimensiones con
output_dimensionality. Recortado así el vector NO viene con norma 1, por eso se normaliza aquí:
la base compara con distancia coseno y el puntaje queda entre -1 y 1.
"""

import math
import os
from functools import lru_cache

DIMENSION = 768
LOTE = 50  # textos por llamada: menos viajes a la API al reindexar


class SinConfigurar(RuntimeError):
    """Falta GEMINI_API_KEY."""


def normalizar(v) -> list[float]:
    norma = math.sqrt(sum(x * x for x in v)) or 1.0
    return [float(x) / norma for x in v]


class Embeddings:
    """Envoltorio mínimo del SDK. En las pruebas se reemplaza por uno falso."""

    def __init__(self, api_key: str, modelo: str):
        from google import genai
        from google.genai import types

        self.types = types
        self.cliente = genai.Client(api_key=api_key)
        self.modelo = modelo

    def vectorizar(self, textos: list[str], tarea: str) -> list[list[float]]:
        vectores: list[list[float]] = []
        for i in range(0, len(textos), LOTE):
            r = self.cliente.models.embed_content(
                model=self.modelo,
                contents=textos[i:i + LOTE],
                config=self.types.EmbedContentConfig(task_type=tarea, output_dimensionality=DIMENSION),
            )
            vectores += [normalizar(e.values) for e in r.embeddings]
        return vectores

    def documentos(self, textos: list[str]) -> list[list[float]]:
        return self.vectorizar(textos, "RETRIEVAL_DOCUMENT") if textos else []

    def consulta(self, texto: str) -> list[float]:
        return self.vectorizar([texto], "RETRIEVAL_QUERY")[0]


@lru_cache
def cliente() -> Embeddings:
    clave = os.environ.get("GEMINI_API_KEY")
    if not clave:
        raise SinConfigurar("Falta la variable de entorno GEMINI_API_KEY")
    return Embeddings(clave, os.environ.get("GEMINI_EMBED_MODEL") or "gemini-embedding-001")
