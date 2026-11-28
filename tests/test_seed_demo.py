"""Pruebas del generador del seed de la demo (scripts/generar_seed_demo.py). No usan base de datos."""

import importlib.util
import re
from pathlib import Path

import pytest

RAIZ = Path(__file__).resolve().parent.parent


def _cargar(nombre, ruta):
    spec = importlib.util.spec_from_file_location(nombre, ruta)
    modulo = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(modulo)
    return modulo


gen = _cargar("generar_seed_demo", RAIZ / "scripts" / "generar_seed_demo.py")
caso = _cargar("caso", RAIZ / "datos" / "caso.py")


@pytest.fixture(scope="module")
def sql():
    return gen.generar_sql()


def _bloque(sql, etiqueta):
    """Contenido de la constante $csv$...$csv$ asignada a la variable `etiqueta`."""
    m = re.search(rf"{etiqueta} constant text := \$csv\$(.*?)\$csv\$", sql, re.S)
    assert m, etiqueta
    return [l for l in m.group(1).split("\n") if l]


def test_archivo_al_dia(sql):
    # supabase/seed_demo.sql debe ser exactamente lo que produce el generador.
    assert (RAIZ / "supabase" / "seed_demo.sql").read_text(encoding="utf-8") == sql


def test_25_platos(sql):
    entradas = re.findall(r"\(rest, '([^']+)', 'Entrada', 0\)", sql)
    segundos = re.findall(r"\(rest, '([^']+)', 'Segundo', 14\)", sql)
    assert sorted(entradas) == sorted(caso.ENTRADAS)
    assert sorted(segundos) == sorted(caso.SEGUNDOS)
    assert len(entradas) + len(segundos) == 25


def test_15_insumos(sql):
    nombres = re.findall(r"\(rest, '([^']+)', '(?:g|ml|unid)', ", sql)
    assert sorted(nombres) == sorted(caso.INSUMOS)
    assert len(nombres) == 15


def test_156_dias_de_ventas(sql):
    lineas = _bloque(sql, "v_ventas")
    assert len(lineas) == 1560
    assert len({l.split("|")[0] for l in lineas}) == 156
    plan = _bloque(sql, "v_plan")
    assert len(plan) == 156


def test_recetas_con_insumos_existentes(sql):
    m = re.search(r"insert into public\.recetas .*?from \(values\n(.*?)\n  \) x\(plato", sql, re.S)
    filas = re.findall(r"\('([^']+)','([^']+)',([\d.]+)\)", m.group(1))
    assert filas
    platos = set(caso.ENTRADAS) | set(caso.SEGUNDOS)
    assert {p for p, _, _ in filas} == platos
    assert {i for _, i, _ in filas} <= set(caso.INSUMOS)


def test_puntos_de_reorden_en_presentaciones(sql):
    datos = gen.calcular_insumos(caso, gen.leer_ventas(), sorted({v[0] for v in gen.leer_ventas()}))
    bajos = [n for n, f in datos.items() if f["stock"] < f["punto"]]
    assert 3 <= len(bajos) <= 4
    for f in datos.values():
        assert f["punto"] > 0 and f["punto"] % f["pres"] == 0


def test_solo_toca_el_restaurante_demo(sql):
    assert "delete from public.restaurantes" not in sql
    assert "perfiles where" not in sql
    for linea in re.findall(r"^\s*delete from public\.\w+.*$", sql, re.M):
        assert "restaurante_id = rest" in linea
