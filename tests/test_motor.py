"""Pruebas del motor de reabastecimiento con casos calculados a mano (sin tocar Supabase).

Caso base: hoy = miércoles 18-nov-2026, sin ventas hoy → el horizonte empieza hoy.
Se fija el pronóstico en 40 menús por día (monkeypatch de pronostico.pronosticar) para probar pedido.py
por separado; Holt-Winters se prueba aparte, con una serie periódica.
"""

import math
from datetime import date, timedelta

import numpy as np
import pytest

from api import db
from api.auth import Usuario
from api.motor import pedido, pronostico
from tests.test_api import R1, R2
from tests.test_ganancias import HOY, Consulta2, BaseFalsa2, usar

U = Usuario(user_id="u1", restaurante_id=R1, rol="admin")


class Consulta3(Consulta2):
    def range(self, desde, hasta):
        self.filas = self.filas[desde : hasta + 1]
        return self


class BaseFalsa3(BaseFalsa2):
    def table(self, nombre):
        return Consulta3(self.tablas.get(nombre, []), self, nombre)


def usar3(monkeypatch, tablas, hoy=HOY):
    falsa = BaseFalsa3(tablas)
    monkeypatch.setattr(db, "cliente", lambda: falsa)
    monkeypatch.setattr(db, "hoy_lima", lambda: hoy)
    return falsa


def dias_atras(hasta: date, n: int) -> list[date]:
    """Los n días operativos que terminan en `hasta`, en orden."""
    out, d = [], hasta
    while len(out) < n:
        if d.weekday() < 6:
            out.append(d)
        d -= timedelta(days=1)
    return out[::-1]


# Platos: 1 y 2 segundos, 3 entrada, 5 segundo que nunca se planifica.
PLATOS = [
    {"id": 1, "restaurante_id": R1, "categoria": "Segundo"},
    {"id": 2, "restaurante_id": R1, "categoria": "Segundo"},
    {"id": 3, "restaurante_id": R1, "categoria": "Entrada"},
    {"id": 5, "restaurante_id": R1, "categoria": "Segundo"},
    {"id": 9, "restaurante_id": R2, "categoria": "Segundo"},
]
# Insumo 10 (Z): A lleva 100, B lleva 50. Insumo 11: solo el plato 5 (nunca planificado). Insumo 12: la entrada.
RECETAS = [
    {"plato_id": 1, "insumo_id": 10, "cantidad": 100},
    {"plato_id": 2, "insumo_id": 10, "cantidad": 50},
    {"plato_id": 5, "insumo_id": 11, "cantidad": 300},
    {"plato_id": 3, "insumo_id": 12, "cantidad": 10},
]


def insumo(id, nombre, stock, presentacion=250, cada=6, r=R1, **extra):
    return {
        "id": id, "restaurante_id": r, "nombre": nombre, "unidad": "g", "stock": stock, "presentacion_compra": presentacion,
        "costo_unitario": 0.01, "en_recetas": True, "activo": True, "nivel": "Bajo", "dias_restantes": 2.0,
        "cada_dias": cada, "z": 1.65, **extra,
    }


def tablas_base(n_dias=24, hasta=date(2026, 11, 17), con_hoy=False, stock10=1000):
    """Cada día: segundos A=0.6 y B=0.4 de los menús, y todos los menús con la entrada 3.
    Los menús alternan 35 y 45 (A: 21/27, B: 14/18)."""
    ventas, consumo, plan = [], [], {}
    dias = dias_atras(hasta, n_dias)
    for k, d in enumerate(dias):
        menus = 35 if k % 2 == 0 else 45
        a, b = menus * 3 // 5, menus * 2 // 5
        for pid, c in ((1, a), (2, b), (3, menus)):
            ventas.append({"restaurante_id": R1, "plato_id": pid, "dia": d.isoformat(), "cantidad": c})
        consumo.append({"restaurante_id": R1, "insumo_id": 10, "dia": d.isoformat(), "consumo": a * 100 + b * 50})
        consumo.append({"restaurante_id": R1, "insumo_id": 12, "dia": d.isoformat(), "consumo": menus * 10})
    if con_hoy:
        ventas.append({"restaurante_id": R1, "plato_id": 1, "dia": HOY.isoformat(), "cantidad": 1})
    ventas.append({"restaurante_id": R2, "plato_id": 9, "dia": "2026-11-17", "cantidad": 999})
    # Plan: A, B y la entrada todos los días, del primer día del historial a 10 días después de hoy.
    d = dias[0]
    while d < HOY + timedelta(days=10):
        if d.weekday() < 6:
            plan[d] = [1, 2, 3]
        d += timedelta(days=1)
    return {
        "platos": PLATOS,
        "recetas": RECETAS,
        "ventas_por_plato_dia": ventas,
        "consumo_diario_insumo": consumo,
        "menu_planificado": [{"restaurante_id": R1, "fecha": d.isoformat(), "plato_id": p} for d, ps in plan.items() for p in ps],
        "insumos_resumen": [
            insumo(10, "Z", stock10), insumo(11, "Sin plan", 0), insumo(12, "Entrada", 0), insumo(99, "Ajeno", 0, r=R2),
        ],
        "insumos": [
            insumo(10, "Z", stock10), insumo(11, "Sin plan", 0), insumo(12, "Entrada", 0), insumo(99, "Ajeno", 0, r=R2),
        ],
    }


@pytest.fixture
def fijo40(monkeypatch):
    """Pronóstico y ajuste constantes en 40 menús por día."""
    monkeypatch.setattr(pronostico, "pronosticar", lambda v, h: (np.full(h, 40.0), np.full(len(v), 40.0)))


# ---------- participación ----------

def test_participacion_sin_plan_usa_lo_vendido():
    cat = {1: "Segundo", 2: "Segundo", 3: "Entrada"}
    d1, d2 = date(2026, 11, 2), date(2026, 11, 3)
    ventas = {(d1, 1): 6, (d1, 2): 4, (d2, 1): 10}
    part = pedido.participaciones(cat, ventas, {})
    assert part[1] == pytest.approx(16 / 20)  # ofrecido d1 y d2
    assert part[2] == pytest.approx(4 / 10)  # solo se ofreció d1
    assert part[3] is None
    r = pedido.repartir([1, 2], cat, part)
    assert r[1] == pytest.approx(0.8 / 1.2) and r[2] == pytest.approx(0.4 / 1.2)


def test_participacion_con_plan_cuenta_los_dias_planificados_sin_ventas():
    cat = {1: "Segundo", 2: "Segundo"}
    d1, d2 = date(2026, 11, 2), date(2026, 11, 3)
    ventas = {(d1, 1): 6, (d1, 2): 4, (d2, 1): 10}
    part = pedido.participaciones(cat, ventas, {d2: {1, 2}})  # d2 tiene plan y B estaba en él
    assert part[2] == pytest.approx(4 / 20)
    assert part[1] == pytest.approx(16 / 20)


def test_plato_sin_historia_recibe_el_promedio_de_los_demas():
    cat = {1: "Segundo", 2: "Segundo", 4: "Segundo", 3: "Entrada"}
    r = pedido.repartir([1, 2, 4, 3], cat, {1: 0.8, 2: 0.2, 4: None, 3: None})
    assert r[1] == pytest.approx(0.8 / 1.5) and r[2] == pytest.approx(0.2 / 1.5) and r[4] == pytest.approx(0.5 / 1.5)
    assert r[3] == pytest.approx(1.0)  # única entrada
    assert pedido.repartir([1, 2], cat, {}) == {1: 0.5, 2: 0.5}  # nadie con historia: partes iguales


# ---------- pedido, caso calculado a mano ----------

def test_pedido_caso_a_mano(monkeypatch, fijo40):
    usar3(monkeypatch, tablas_base())
    p = pedido.calcular_pedido(U)
    assert p["inicio"] == "2026-11-18"
    lineas = {l["insumo_id"]: l for l in p["lineas"]}
    # Insumo Z: 40 menús × (0.6×100 + 0.4×50) = 3200 por día × 6 días operativos (mié 18 a mar 24) = 19200.
    # Residuo diario = real − 3200 = ±400 (24 días): σ = 400·√(24/23); SS = 1.65·σ·√6 ≈ 1651.5.
    ss = 1.65 * 400 * math.sqrt(24 / 23) * math.sqrt(6)
    assert ss == pytest.approx(1651.5, abs=0.1)
    # 19200 + 1651.5 − 1000 de stock = 19851.5 → a presentaciones de 250 g: 80 × 250 = 20000.
    z = lineas[10]
    assert z["cantidad"] == 20000
    assert z["costo_estimado"] == 200.0
    assert z["nombre"] == "Z" and z["nivel"] == "Bajo" and z["dias_restantes"] == 2.0 and z["stock"] == 1000
    # Entrada (1 por menú, 10 g): consumo 40×10×6 = 2400; sin residuos reales distintos de ±100 → SS propio.
    # real = menús×10 = 350/450, estimado 400 → ±50: SS = 1.65·50·√(24/23)·√6 ≈ 206.4; 2606.4 → 2750.
    assert lineas[12]["cantidad"] == 2750
    # El insumo del plato nunca planificado y el de otro restaurante no aparecen.
    assert set(lineas) == {10, 12}
    assert set(z) == {
        "insumo_id", "nombre", "unidad", "nivel", "stock", "dias_restantes", "cantidad",
        "presentacion_compra", "costo_unitario", "costo_estimado",
    }


def test_stock_alto_no_genera_linea(monkeypatch, fijo40):
    usar3(monkeypatch, tablas_base(stock10=50000))
    assert 10 not in {l["insumo_id"] for l in pedido.calcular_pedido(U)["lineas"]}


def test_horizonte_empieza_manana_si_hoy_ya_tiene_ventas(monkeypatch, fijo40):
    t = tablas_base(con_hoy=True)
    # El plan de mañana en adelante cambia: solo el plato 2 (50 g) el jueves 19 y siguientes.
    t["menu_planificado"] = [f for f in t["menu_planificado"] if f["fecha"] <= HOY.isoformat()]
    for d in dias_operativos_desde(date(2026, 11, 19), 10):
        t["menu_planificado"].append({"restaurante_id": R1, "fecha": d.isoformat(), "plato_id": 2})
    usar3(monkeypatch, t)
    p = pedido.calcular_pedido(U)
    assert p["inicio"] == "2026-11-19"
    z = next(l for l in p["lineas"] if l["insumo_id"] == 10)
    # Cada día: 40 menús × participación de B (única planificada = 1) × 50 g = 2000; × 6 = 12000.
    # Los residuos se miden con los platos ofrecidos cada día histórico (no cambian) y el SS aporta ≥ 0.
    assert 12000 - 1000 <= z["cantidad"] <= 12000 + 3000


def dias_operativos_desde(inicio, n):
    return pronostico.dias_operativos(inicio, n)


def test_menos_de_24_dias_con_ventas_devuelve_none(monkeypatch, fijo40):
    usar3(monkeypatch, tablas_base(n_dias=23))
    assert pedido.calcular_pedido(U) is None
    usar3(monkeypatch, tablas_base(n_dias=24))
    assert pedido.calcular_pedido(U) is not None


def test_sin_plato_planificado_en_el_horizonte_devuelve_none(monkeypatch, fijo40):
    t = tablas_base()
    t["menu_planificado"] = [f for f in t["menu_planificado"] if f["fecha"] < HOY.isoformat()]
    usar3(monkeypatch, t)
    assert pedido.calcular_pedido(U) is None


def test_sin_segundos_devuelve_none(monkeypatch, fijo40):
    t = tablas_base()
    t["platos"] = [p for p in PLATOS if p["categoria"] != "Segundo"]
    usar3(monkeypatch, t)
    assert pedido.calcular_pedido(U) is None


def test_lista_usa_el_motor_y_marca_el_metodo(monkeypatch, fijo40):
    from fastapi.testclient import TestClient
    from api import auth
    from api.index import app
    from tests.test_api import TOKENS
    from tests.test_ganancias import PERFILES

    t = {**tablas_base(), "perfiles": PERFILES}
    usar3(monkeypatch, t)
    monkeypatch.setattr(auth, "validar_token", lambda tk: TOKENS.get(tk))
    r = TestClient(app).get("/api/lista-compras", headers={"Authorization": "Bearer token-u1"}).json()
    assert r["metodo"] == "motor"
    assert {l["insumo_id"] for l in r["lineas"]} == {10, 12}
    assert r["costo_total"] == 227.5  # 200 + 27.5


# ---------- pronóstico ----------

def test_serie_omite_domingos_y_rellena_dias_sin_ventas():
    ventas = [
        {"plato_id": 1, "dia": "2026-11-14", "cantidad": 10},  # sábado
        {"plato_id": 1, "dia": "2026-11-15", "cantidad": 99},  # domingo: se omite
        {"plato_id": 3, "dia": "2026-11-16", "cantidad": 7},  # entrada: no cuenta
        {"plato_id": 1, "dia": "2026-11-18", "cantidad": 4},
        {"plato_id": 2, "dia": "2026-11-18", "cantidad": 6},
    ]
    dias, vals = pronostico.serie_menus(ventas, {1, 2})
    assert dias == [date(2026, 11, 14), date(2026, 11, 16), date(2026, 11, 17), date(2026, 11, 18)]
    assert vals == [10, 0, 0, 10]


def test_pocos_datos_usa_el_promedio():
    pron, ajus = pronostico.pronosticar([10, 20, 30], 4)
    assert list(pron) == [20.0] * 4 and list(ajus) == [20.0] * 3
    pron, _ = pronostico.pronosticar([], 2)
    assert list(pron) == [0.0, 0.0]


def test_holt_winters_sigue_un_ciclo_semanal():
    ciclo = [30, 35, 40, 40, 45, 50]
    pron, ajus = pronostico.pronosticar(ciclo * 6, 6)
    assert len(ajus) == 36 and (pron >= 0).all()
    assert np.allclose(pron, ciclo, atol=1.0)
    assert np.allclose(ajus, ciclo * 6, atol=1.0)


def test_proyectar_cuenta_dias_operativos_hasta_la_fecha():
    dias = dias_atras(date(2026, 11, 14), 24)  # termina el sábado 14
    vals = [40.0] * 24
    futuros, ajus = pronostico.proyectar(dias, vals, [date(2026, 11, 16), date(2026, 11, 17)])  # lun y mar
    assert futuros[date(2026, 11, 16)] == pytest.approx(40.0, abs=0.5) and len(ajus) == 24
