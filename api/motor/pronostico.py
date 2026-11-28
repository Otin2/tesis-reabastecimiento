"""Pronóstico de menús vendidos por día operativo (lunes a sábado; los domingos no se cuentan)."""

import warnings
from datetime import date, timedelta

import numpy as np
from statsmodels.tsa.holtwinters import ExponentialSmoothing

PERIODO = 6  # días operativos por semana
MIN_DATOS = 2 * PERIODO  # menos de 2 ciclos completos: promedio simple


def fecha(x) -> date:
    return date.fromisoformat(str(x)[:10])


def es_operativo(d: date) -> bool:
    return d.weekday() < 6


def dias_operativos(inicio: date, n: int) -> list[date]:
    """Los n días operativos que empiezan en `inicio` (incluido, si lo es)."""
    dias, d = [], inicio
    while len(dias) < n:
        if es_operativo(d):
            dias.append(d)
        d += timedelta(days=1)
    return dias


def serie_menus(ventas: list[dict], segundos: set) -> tuple[list[date], list[float]]:
    """Menús vendidos por día = platos 'Segundo' vendidos. `ventas`: filas de ventas_por_plato_dia.

    Devuelve los días operativos desde la primera hasta la última venta, con 0 en los que no vendieron.
    """
    por_dia: dict[date, float] = {}
    for f in ventas:
        d = fecha(f["dia"])
        if f["plato_id"] in segundos and es_operativo(d):
            por_dia[d] = por_dia.get(d, 0.0) + float(f["cantidad"] or 0)
    if not por_dia:
        return [], []
    dias = [d for d in (min(por_dia) + timedelta(days=k) for k in range((max(por_dia) - min(por_dia)).days + 1)) if es_operativo(d)]
    return dias, [por_dia.get(d, 0.0) for d in dias]


def pronosticar(valores: list[float], h: int) -> tuple[np.ndarray, np.ndarray]:
    """(pronóstico de h días, valores ajustados de la serie). Nunca negativos.

    Holt-Winters aditivo con ciclo de 6 días. Con menos de 12 días: promedio de los últimos 6 (o los que haya).
    """
    y = np.asarray(valores, dtype=float)
    if len(y) < MIN_DATOS:
        media = float(y[-PERIODO:].mean()) if len(y) else 0.0
        return np.full(h, media), np.full(len(y), media)
    with warnings.catch_warnings():
        warnings.simplefilter("ignore")
        ajuste = ExponentialSmoothing(
            y, trend=None, seasonal="add", seasonal_periods=PERIODO, initialization_method="estimated"
        ).fit()
        return np.maximum(np.asarray(ajuste.forecast(h)), 0.0), np.maximum(np.asarray(ajuste.fittedvalues), 0.0)


def proyectar(dias: list[date], valores: list[float], objetivo: list[date]) -> tuple[dict[date, float], list[float]]:
    """Menús pronosticados para cada fecha operativa de `objetivo` (posteriores a la serie) y ajustados de la serie.

    Si la serie termina antes de hoy, el modelo avanza los días operativos que falten hasta cada fecha.
    """
    pasos: dict[date, int] = {}
    d, n = dias[-1], 0
    while d < max(objetivo):
        d += timedelta(days=1)
        if es_operativo(d):
            n += 1
            pasos[d] = n
    pron, ajustados = pronosticar(valores, max(n, 1))
    reciente = float(np.mean(valores[-PERIODO:]))
    return {f: float(pron[pasos[f] - 1]) if f in pasos else reciente for f in objetivo}, [float(a) for a in ajustados]
