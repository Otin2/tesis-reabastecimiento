"""Pruebas de /api/menu-planificado con la base falsa (hoy = miércoles 18-nov-2026)."""

import pytest

from tests.test_api import R1, R2, api, h  # noqa: F401  (api es fixture)
from tests.test_ganancias import PERFILES, usar


def plan(fecha, plato_id, r=R1):
    return {"restaurante_id": r, "fecha": fecha, "plato_id": plato_id}


TABLAS = {
    "perfiles": PERFILES,
    "platos": [
        {"id": 1, "restaurante_id": R1, "nombre": "Sopa", "categoria": "Entrada", "activo": True},
        {"id": 2, "restaurante_id": R1, "nombre": "Lomo", "categoria": "Segundo", "activo": True},
        {"id": 3, "restaurante_id": R1, "nombre": "Arroz", "categoria": "Segundo", "activo": True},
        {"id": 4, "restaurante_id": R1, "nombre": "Viejo", "categoria": "Segundo", "activo": False},
        {"id": 9, "restaurante_id": R2, "nombre": "Ajeno", "categoria": "Segundo", "activo": True},
    ],
    "menu_planificado": [
        plan("2026-11-16", 2),
        plan("2026-11-16", 1),
        plan("2026-11-18", 3),
        plan("2026-11-23", 2),  # semana siguiente: no entra
        plan("2026-11-16", 9, r=R2),
    ],
}


@pytest.fixture
def base(monkeypatch):
    return usar(monkeypatch, TABLAS)


def test_sin_token_401(api, base):
    assert api.get("/api/menu-planificado").status_code == 401
    assert api.put("/api/menu-planificado", json={"fecha": "2026-11-18", "plato_ids": [1]}).status_code == 401
    assert base.llamadas == []


def test_semana_del_restaurante(api, base):
    d = api.get("/api/menu-planificado", headers=h("token-u1")).json()
    assert d["desde"] == "2026-11-16"
    assert [x["fecha"] for x in d["dias"]] == [f"2026-11-{n}" for n in range(16, 22)]
    assert d["dias"][0]["plato_ids"] == [1, 2]
    assert d["dias"][2]["plato_ids"] == [3]
    assert d["dias"][1]["plato_ids"] == []
    assert [p["id"] for p in d["platos"]] == [1, 3, 2]  # activos, por categoría y nombre; sin el inactivo ni el ajeno
    otro = api.get("/api/menu-planificado", headers=h("token-u2")).json()
    assert otro["dias"][0]["plato_ids"] == [9]


def test_desde_usa_el_lunes_de_esa_semana(api, base):
    d = api.get("/api/menu-planificado?desde=2026-11-25", headers=h("token-u1")).json()
    assert d["desde"] == "2026-11-23"
    assert d["dias"][0]["plato_ids"] == [2]


def test_guardar_manda_el_restaurante_del_token(api, base):
    r = api.put("/api/menu-planificado", json={"fecha": "2026-11-19", "plato_ids": [3, 1, 3], "restaurante_id": R2}, headers=h("token-u1"))
    assert r.status_code == 200
    assert base.llamadas == [("guardar_menu_dia", {"p_restaurante": R1, "p_fecha": "2026-11-19", "p_platos": [1, 3]})]


def test_domingo_rechazado(api, base):
    r = api.put("/api/menu-planificado", json={"fecha": "2026-11-22", "plato_ids": [1]}, headers=h("token-u1"))
    assert r.status_code == 422
    assert "domingo" in r.json()["detail"]
    assert base.llamadas == []
