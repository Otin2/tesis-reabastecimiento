"""Valida el token de Supabase y obtiene el restaurante del usuario.

`restaurante_id` sale SIEMPRE de aquí (tabla perfiles), nunca del body ni del LLM.
"""

import hashlib
import threading
import time
from dataclasses import dataclass
from functools import lru_cache

import httpx
from fastapi import Header, HTTPException

from api import db


@dataclass(frozen=True)
class Usuario:
    user_id: str
    restaurante_id: str
    rol: str


@lru_cache
def http() -> httpx.Client:
    # Un cliente reutilizado mantiene la conexión abierta: sin él cada pedido repetía el saludo TLS.
    return httpx.Client(timeout=10)


# Cada pedido validaba el token en Supabase Auth y buscaba el perfil: dos idas y vueltas (~1 s) ANTES
# de la consulta real, así que cada cambio de página tardaba. Se recuerda el resultado poco tiempo.
# Se guarda el hash del token (no el token) y nunca más allá de que venza.
CACHE_SEGUNDOS = 60
_cache: dict[str, tuple[float, "Usuario"]] = {}
_candado = threading.Lock()


def _clave(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


def _vence(token: str) -> float | None:
    """exp del JWT (sin verificar la firma: solo sirve para no recordar un token más allá de su vencimiento;
    la validez la decide siempre Supabase Auth en validar_token)."""
    import base64
    import json

    try:
        carga = token.split(".")[1]
        datos = json.loads(base64.urlsafe_b64decode(carga + "=" * (-len(carga) % 4)))
        return float(datos["exp"])
    except Exception:  # noqa: BLE001
        return None


def limpiar_cache():
    with _candado:
        _cache.clear()


def validar_token(token: str) -> str | None:
    """Devuelve el id del usuario si Supabase Auth acepta el token; si no, None.

    Se consulta /auth/v1/user por HTTP en lugar de usar `cliente().auth`, para no
    tocar la sesión del cliente compartido de la service role.
    """
    try:
        r = http().get(
            f"{db.env('SUPABASE_URL')}/auth/v1/user",
            headers={"apikey": db.env("SUPABASE_SERVICE_ROLE_KEY"), "Authorization": f"Bearer {token}"},
            timeout=10,
        )
    except httpx.HTTPError:
        raise HTTPException(503, "No se pudo verificar la sesión. Intenta de nuevo.")
    if r.status_code != 200:
        return None
    return r.json().get("id")


def buscar_perfil(user_id: str) -> dict | None:
    filas = (
        db.cliente().table("perfiles").select("restaurante_id,rol").eq("user_id", user_id).limit(1).execute().data
    )
    return filas[0] if filas else None


def usuario_actual(authorization: str | None = Header(default=None)) -> Usuario:
    """Dependencia de FastAPI para todas las rutas salvo /api/health."""
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(401, "Falta el token de sesión")
    token = authorization[7:].strip()
    clave, ahora = _clave(token), time.time()
    with _candado:
        guardado = _cache.get(clave)
    if guardado and guardado[0] > ahora:
        return guardado[1]
    user_id = validar_token(token)
    if not user_id:
        raise HTTPException(401, "Sesión inválida o vencida")
    perfil = buscar_perfil(user_id)
    if not perfil:
        raise HTTPException(403, "Tu cuenta no tiene un restaurante asignado")
    u = Usuario(user_id=user_id, restaurante_id=perfil["restaurante_id"], rol=perfil["rol"])
    hasta = min(ahora + CACHE_SEGUNDOS, _vence(token) or ahora + CACHE_SEGUNDOS)
    with _candado:
        if len(_cache) > 1000:  # tope simple: nunca crece sin control
            _cache.clear()
        _cache[clave] = (hasta, u)
    return u
