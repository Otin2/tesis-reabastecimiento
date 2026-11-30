"""Pruebas del agente y de /api/chat con Gemini y la base falsos (no llaman a Gemini ni a Supabase).

Verifican: el modelo elige una función y el backend la ejecuta con el restaurante del token; fuera de tema no
hace la segunda llamada; las propuestas solo escriben en acciones_pendientes; confirmar y cancelar.
"""

import pytest

from api.agente import enrutador, funciones
from api.agente import instrucciones as I
from tests.test_api import R1, R2, api, h  # noqa: F401  (api es fixture)
from tests.test_ganancias import HOY, PERFILES, BaseFalsa2, Consulta2, usar

U1 = "u1"


class Consulta3(Consulta2):
    """Agrega update() a la base falsa: aplica los cambios a las filas que quedan tras los filtros."""

    def update(self, cambios):
        self.cambios = cambios
        return self

    def execute(self):
        if getattr(self, "cambios", None) is not None:
            for f in self.filas:
                f.update(self.cambios)
        return super().execute()


class BaseFalsa3(BaseFalsa2):
    def table(self, nombre):
        return Consulta3(self.tablas.get(nombre, []), self, nombre)


class GeminiFalso:
    def __init__(self, funcion, args=None, error=None):
        self.funcion, self.args, self.error = funcion, args or {}, error
        self.redacciones = []

    def elegir(self, texto):
        if self.error:
            raise self.error
        return self.funcion, dict(self.args)

    def redactar(self, texto, funcion, resultado):
        self.redacciones.append((funcion, resultado))
        return "respuesta redactada"


def tablas():
    return {
        "perfiles": PERFILES,
        "insumos_resumen": [
            {"id": 1, "restaurante_id": R1, "nombre": "Papa", "unidad": "g", "stock": 12500, "punto_reorden": 15000,
             "nivel": "Bajo", "dias_restantes": 2.1, "en_recetas": True, "costo_unitario": 0.0047, "activo": True},
            {"id": 2, "restaurante_id": R1, "nombre": "Pollo", "unidad": "g", "stock": 3000, "punto_reorden": 8000,
             "nivel": "Crítico", "dias_restantes": 0.4, "en_recetas": True, "costo_unitario": 0.007, "activo": True},
            {"id": 3, "restaurante_id": R1, "nombre": "Aceite", "unidad": "ml", "stock": 4000, "punto_reorden": 2000,
             "nivel": None, "dias_restantes": 9.0, "en_recetas": True, "costo_unitario": 0.006, "activo": True},
            {"id": 9, "restaurante_id": R2, "nombre": "Papa", "unidad": "g", "stock": 999999, "punto_reorden": 1,
             "nivel": None, "dias_restantes": 99, "en_recetas": True, "costo_unitario": 1, "activo": True},
        ],
        "platos": [
            {"id": 10, "restaurante_id": R1, "nombre": "Pollada", "categoria": "Segundo", "precio": 14, "activo": True},
            {"id": 11, "restaurante_id": R1, "nombre": "Lomo saltado", "categoria": "Segundo", "precio": 14, "activo": True},
            {"id": 12, "restaurante_id": R1, "nombre": "Papa a la huancaína", "categoria": "Entrada", "precio": 0, "activo": True},
            {"id": 90, "restaurante_id": R2, "nombre": "Pollada", "categoria": "Segundo", "precio": 99, "activo": True},
        ],
        "ventas_por_plato_dia": [
            {"restaurante_id": R1, "plato_id": 10, "dia": "2026-11-16", "cantidad": 12, "ventas": 168},
            {"restaurante_id": R1, "plato_id": 11, "dia": "2026-11-17", "cantidad": 8, "ventas": 112},
            {"restaurante_id": R1, "plato_id": 12, "dia": "2026-11-17", "cantidad": 20, "ventas": 0},
            {"restaurante_id": R1, "plato_id": 10, "dia": "2026-11-15", "cantidad": 50, "ventas": 700},  # domingo de la semana anterior
            {"restaurante_id": R2, "plato_id": 90, "dia": "2026-11-17", "cantidad": 99, "ventas": 9801},
        ],
        "acciones_pendientes": [
            {"id": "11111111-0000-0000-0000-000000000001", "restaurante_id": R1, "user_id": U1, "estado": "pendiente"},
            {"id": "22222222-0000-0000-0000-000000000002", "restaurante_id": R2, "user_id": "u2", "estado": "pendiente"},
        ],
    }


@pytest.fixture
def base(monkeypatch):
    falsa = usar(monkeypatch, {})
    falsa.__class__ = BaseFalsa3
    falsa.tablas = tablas()
    return falsa


def con_modelo(monkeypatch, falso):
    monkeypatch.setattr(enrutador, "modelo", lambda: falso)
    return falso


def insertadas(base, tabla):
    return [f for t, f in base.insertadas if t == tabla]


def test_chat_sin_token_401(api, base):
    assert api.post("/api/chat", json={"texto": "hola"}).status_code == 401


def test_texto_vacio_422(api, base):
    assert api.post("/api/chat", json={"texto": ""}, headers=h("token-u1")).status_code == 422


def test_elige_consultar_stock_con_el_restaurante_del_token(api, base, monkeypatch):
    llm = con_modelo(monkeypatch, GeminiFalso("consultar_stock", {"insumo": "papas", "restaurante_id": R2}))
    r = api.post("/api/chat", json={"texto": "¿Cuánta papa queda?"}, headers=h("token-u1")).json()
    assert r == {"respuesta": "respuesta redactada", "funcion_usada": "consultar_stock"}
    funcion, resultado = llm.redacciones[0]
    assert funcion == "consultar_stock"
    assert resultado["insumo"] == "Papa" and resultado["stock_texto"] == "12.5 kg"  # la de R1, no la de R2
    log = insertadas(base, "log_chat")[0]
    assert log["restaurante_id"] == R1 and log["user_id"] == U1 and log["funcion"] == "consultar_stock" and log["ok"]
    assert log["resultado"]["stock_texto"] == "12.5 kg" and isinstance(log["ms"], int)


def test_fuera_de_tema_no_hace_la_segunda_llamada(api, base, monkeypatch):
    llm = con_modelo(monkeypatch, GeminiFalso("fuera_de_tema"))
    r = api.post("/api/chat", json={"texto": "Cuéntame un chiste"}, headers=h("token-u1")).json()
    assert r == {"respuesta": I.FUERA_DE_TEMA, "funcion_usada": "fuera_de_tema"}
    assert llm.redacciones == []


def test_ventas_de_la_semana_solo_del_restaurante(api, base, monkeypatch):
    llm = con_modelo(monkeypatch, GeminiFalso("ventas_por_plato", {"periodo": "semana"}))
    api.post("/api/chat", json={"texto": "¿Cuánto vendí esta semana?"}, headers=h("token-u1"))
    res = llm.redacciones[0][1]
    # HOY = miércoles 18: la semana va del lunes 16 al 18. El domingo 15 y R2 no entran.
    assert (res["desde"], res["hasta"]) == ("2026-11-16", "2026-11-18")
    assert res["total_texto"] == "S/ 280.00" and res["menus_vendidos"] == 20 and res["platos_vendidos"] == 40
    assert res["mas_vendido"] == "Papa a la huancaína"


def test_propone_ventas_del_dia_sin_escribir_en_el_negocio(api, base, monkeypatch):
    items = [{"plato": "polladas", "cantidad": 12}, {"plato": "lomo", "cantidad": 8}]
    llm = con_modelo(monkeypatch, GeminiFalso("proponer_ventas_dia", {"items": items}))
    r = api.post("/api/chat", json={"texto": "Vendí 12 polladas y 8 lomos"}, headers=h("token-u1")).json()
    assert r["funcion_usada"] == "proponer_ventas_dia"
    assert r["accion"]["tipo"] == "venta"
    assert r["accion"]["resumen"] == "Ventas del día: 12 × Pollada, 8 × Lomo saltado · S/ 280.00"
    assert r["respuesta"] == "Ventas del día: 12 × Pollada, 8 × Lomo saltado · S/ 280.00. ¿Lo guardo?"
    accion = insertadas(base, "acciones_pendientes")[0]
    assert accion["restaurante_id"] == R1 and accion["user_id"] == U1 and accion["id"] == r["accion"]["id"]
    assert accion["payload"] == {"items": [{"plato_id": 10, "cantidad": 12}, {"plato_id": 11, "cantidad": 8}]}
    assert {t for t, _ in base.insertadas} == {"acciones_pendientes", "log_chat"}  # nada en ventas ni movimientos
    assert base.llamadas == [] and llm.redacciones == []


def test_plato_que_no_existe_no_propone_nada(api, base, monkeypatch):
    con_modelo(monkeypatch, GeminiFalso("proponer_ventas_dia", {"items": [{"plato": "ceviche", "cantidad": 3}]}))
    r = api.post("/api/chat", json={"texto": "Vendí 3 ceviches"}, headers=h("token-u1")).json()
    assert "accion" not in r and "ceviche" in r["respuesta"]
    assert insertadas(base, "acciones_pendientes") == []


def test_merma_pasa_a_unidad_base(api, base, monkeypatch):
    con_modelo(monkeypatch, GeminiFalso("proponer_merma", {"insumo": "pollo", "cantidad": 1.5, "unidad": "kg"}))
    r = api.post("/api/chat", json={"texto": "Se malogró kilo y medio de pollo"}, headers=h("token-u1")).json()
    assert r["accion"]["resumen"] == "Merma: 1.5 kg de Pollo"
    assert insertadas(base, "acciones_pendientes")[0]["payload"] == {"insumo_id": 2, "tipo": "merma", "cantidad": 1500.0, "motivo": None}


def test_unidad_que_no_corresponde_no_propone(api, base, monkeypatch):
    con_modelo(monkeypatch, GeminiFalso("proponer_compra", {"insumo": "pollo", "cantidad": 2, "unidad": "L", "costo_total": 20}))
    r = api.post("/api/chat", json={"texto": "Compré 2 litros de pollo"}, headers=h("token-u1")).json()
    assert "accion" not in r and "kg" in r["respuesta"]
    assert insertadas(base, "acciones_pendientes") == []


def test_compra_con_su_costo(api, base, monkeypatch):
    con_modelo(monkeypatch, GeminiFalso("proponer_compra", {"insumo": "aceite", "cantidad": 2, "unidad": "L", "costo_total": 12}))
    r = api.post("/api/chat", json={"texto": "Compré 2 litros de aceite por 12 soles"}, headers=h("token-u1")).json()
    assert r["accion"]["resumen"] == "Compra: 2 L de Aceite · S/ 12.00"
    assert insertadas(base, "acciones_pendientes")[0]["payload"] == {"lineas": [{"insumo_id": 3, "cantidad": 2000.0, "costo_total": 12.0}]}


def test_si_el_modelo_falla_respuesta_amable_sin_cifras(api, base, monkeypatch):
    con_modelo(monkeypatch, GeminiFalso("x", error=RuntimeError("se cayó")))
    r = api.post("/api/chat", json={"texto": "¿Cuánto pollo queda?"}, headers=h("token-u1")).json()
    assert r == {"respuesta": I.ERROR, "funcion_usada": "error"}
    assert insertadas(base, "log_chat")[0]["ok"] is False


def test_sin_clave_de_gemini(api, base, monkeypatch):
    monkeypatch.delenv("GEMINI_API_KEY", raising=False)
    enrutador.modelo.cache_clear()
    r = api.post("/api/chat", json={"texto": "¿Cuánto pollo queda?"}, headers=h("token-u1")).json()
    assert r["respuesta"] == I.SIN_CONFIGURAR


def test_confirmar_con_el_restaurante_y_usuario_del_token(api, base):
    acc = "11111111-0000-0000-0000-000000000001"
    assert api.post(f"/api/chat/acciones/{acc}/confirmar", headers=h("token-u1")).status_code == 200
    assert base.llamadas == [("confirmar_accion", {"p_restaurante": R1, "p_usuario": U1, "p_accion": acc})]
    assert api.post("/api/chat/acciones/no-es-uuid/confirmar", headers=h("token-u1")).status_code == 422
    assert api.post(f"/api/chat/acciones/{acc}/confirmar").status_code == 401


def test_cancelar_solo_lo_propio_y_pendiente(api, base):
    propia, ajena = "11111111-0000-0000-0000-000000000001", "22222222-0000-0000-0000-000000000002"
    assert api.post(f"/api/chat/acciones/{propia}/cancelar", headers=h("token-u1")).json() == {"ok": True}
    assert base.tablas["acciones_pendientes"][0]["estado"] == "cancelada"
    r = api.post(f"/api/chat/acciones/{propia}/cancelar", headers=h("token-u1"))  # ya no está pendiente
    assert r.status_code == 400 and r.json()["detail"] == "La acción no existe o ya se resolvió"
    assert api.post(f"/api/chat/acciones/{ajena}/cancelar", headers=h("token-u1")).status_code == 400
    assert base.tablas["acciones_pendientes"][1]["estado"] == "pendiente"


@pytest.mark.parametrize("buscado,esperado", [
    ("papa", "Papa amarilla"), ("PAPAS", "Papa amarilla"), ("aji", "Ají"), ("cebolla roja", "Cebolla"),
    ("lomos", "Lomo saltado"), ("xyz", None),
])
def test_busqueda_aproximada(buscado, esperado):
    filas = [{"nombre": n} for n in ["Papa amarilla", "Ají", "Cebolla", "Lomo saltado", "Pollo"]]
    hallado = funciones.buscar(buscado, filas)
    assert (hallado or {}).get("nombre") == esperado


def test_declaraciones_validas_para_gemini():
    from google.genai import types

    nombres = [types.FunctionDeclaration.model_validate(d).name for d in funciones.DECLARACIONES]
    assert {"consultar_stock", "insumos_por_agotarse", "ventas_por_plato", "margen_por_plato", "pedido_sugerido",
            "buscar_en_memoria", "fuera_de_tema", "proponer_ventas_dia", "proponer_compra", "proponer_merma",
            "proponer_nota"} == set(nombres)
    assert HOY.isoformat() == "2026-11-18"
