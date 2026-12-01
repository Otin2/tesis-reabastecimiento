"""La sesión validada se recuerda poco tiempo: sin esto cada cambio de página pagaba ~1 s de Supabase Auth."""

import base64
import json
import time

import pytest
from fastapi import HTTPException

from api import auth


def jwt(exp: float) -> str:
    carga = base64.urlsafe_b64encode(json.dumps({"exp": exp}).encode()).decode().rstrip("=")
    return f"cabecera.{carga}.firma"


@pytest.fixture
def contador(monkeypatch):
    llamadas = {"token": 0, "perfil": 0}

    def validar(t):
        llamadas["token"] += 1
        return "u1" if t.startswith("cabecera") else None

    def perfil(uid):
        llamadas["perfil"] += 1
        return {"restaurante_id": "r1", "rol": "admin"}

    monkeypatch.setattr(auth, "validar_token", validar)
    monkeypatch.setattr(auth, "buscar_perfil", perfil)
    return llamadas


def test_segundo_pedido_con_el_mismo_token_no_vuelve_a_validar(contador):
    token = jwt(time.time() + 3600)
    u1 = auth.usuario_actual(f"Bearer {token}")
    u2 = auth.usuario_actual(f"Bearer {token}")
    assert u1 == u2 and u1.restaurante_id == "r1"
    assert contador == {"token": 1, "perfil": 1}


def test_no_recuerda_un_token_vencido(contador):
    token = jwt(time.time() - 1)
    auth.usuario_actual(f"Bearer {token}")
    auth.usuario_actual(f"Bearer {token}")
    assert contador["token"] == 2


def test_no_recuerda_mas_alla_de_los_segundos_de_cache(contador, monkeypatch):
    token = jwt(time.time() + 3600)
    auth.usuario_actual(f"Bearer {token}")
    ahora = time.time()
    monkeypatch.setattr(auth.time, "time", lambda: ahora + auth.CACHE_SEGUNDOS + 1)
    auth.usuario_actual(f"Bearer {token}")
    assert contador["token"] == 2


def test_un_token_rechazado_no_se_recuerda(contador):
    with pytest.raises(HTTPException) as e:
        auth.usuario_actual("Bearer malo")
    assert e.value.status_code == 401
    with pytest.raises(HTTPException):
        auth.usuario_actual("Bearer malo")
    assert contador["token"] == 2
