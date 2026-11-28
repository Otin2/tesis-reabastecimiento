"""Acceso a Supabase con la service role. SOLO backend.

La service role salta el RLS: las vistas devuelven filas de TODOS los restaurantes.
Por eso toda lectura pasa por `leer()`, que siempre filtra por el restaurante del token.
"""

import os
from functools import lru_cache

from postgrest.exceptions import APIError
from supabase import Client, create_client


class ConfigError(RuntimeError):
    """Falta una variable de entorno."""


class ErrorNegocio(Exception):
    """La base rechazó la operación (p. ej. 'La venta ya está anulada')."""


def env(nombre: str) -> str:
    valor = os.environ.get(nombre)
    if not valor:
        raise ConfigError(f"Falta la variable de entorno {nombre}")
    return valor


@lru_cache
def cliente() -> Client:
    # Se crea al primer uso, así /api/health y los tests funcionan sin claves.
    return create_client(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"))


def leer(usuario, tabla: str, columnas: str = "*"):
    """Consulta una tabla o vista ya filtrada por el restaurante del usuario."""
    return cliente().table(tabla).select(columnas).eq("restaurante_id", usuario.restaurante_id)


def rpc(funcion: str, params: dict):
    """Llama a una función SQL. Los `raise exception` de la base llegan como ErrorNegocio."""
    try:
        return cliente().rpc(funcion, params).execute().data
    except APIError as e:
        # P0001 = raise exception en plpgsql: el mensaje está pensado para el usuario.
        if e.code == "P0001":
            raise ErrorNegocio(e.message) from e
        raise


def insertar(usuario, tabla: str, fila: dict):
    """Inserta una fila con el restaurante del usuario (pisa cualquier restaurante_id recibido)."""
    return cliente().table(tabla).insert({**fila, "restaurante_id": usuario.restaurante_id}).execute().data


def hoy_lima():
    """Fecha de hoy en Lima (las vistas cortan los días en esa zona horaria)."""
    from datetime import datetime
    from zoneinfo import ZoneInfo

    return datetime.now(ZoneInfo("America/Lima")).date()


def leer_todo(consulta_fn, bloque: int = 1000) -> list:
    """Trae todas las filas de una consulta, en bloques (Supabase devuelve como máximo 1000 por respuesta).

    `consulta_fn()` arma la consulta desde cero en cada llamada, p. ej.
    `lambda: leer(u, "vista", "a,b").order("dia")`. Conviene ordenar para que los bloques no se mezclen.
    """
    filas: list = []
    desde = 0
    while True:
        datos = consulta_fn().range(desde, desde + bloque - 1).execute().data
        filas += datos
        if len(datos) < bloque:
            return filas
        desde += bloque
