"""Menú planificado: qué platos se ofrecen cada día (lunes a sábado). Lo usa el motor de reabastecimiento."""

from datetime import date, timedelta

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel

from api import db
from api.auth import Usuario, usuario_actual
from api.db import leer, rpc

router = APIRouter(prefix="/api")


@router.get("/menu-planificado")
def ver_menu_planificado(desde: date | None = None, u: Usuario = Depends(usuario_actual)):
    dia = desde or db.hoy_lima()
    lunes = dia - timedelta(days=dia.weekday())
    fechas = [lunes + timedelta(days=i) for i in range(6)]
    filas, platos = db.en_paralelo(
        lambda: leer(u, "menu_planificado", "fecha,plato_id")
        .gte("fecha", fechas[0].isoformat()).lte("fecha", fechas[-1].isoformat()).execute().data,
        lambda: leer(u, "platos", "id,nombre,categoria").eq("activo", True).execute().data,
    )
    por_dia: dict[str, list] = {f.isoformat(): [] for f in fechas}
    for f in filas:
        por_dia.setdefault(str(f["fecha"])[:10], []).append(f["plato_id"])
    platos.sort(key=lambda p: (p["categoria"], p["nombre"]))
    return {
        "desde": lunes.isoformat(),
        "dias": [{"fecha": k, "plato_ids": sorted(v)} for k, v in sorted(por_dia.items())],
        "platos": platos,
    }


class MenuDia(BaseModel):
    fecha: date
    plato_ids: list[int]


@router.put("/menu-planificado")
def guardar_menu_planificado(m: MenuDia, u: Usuario = Depends(usuario_actual)):
    if m.fecha.weekday() == 6:
        raise HTTPException(422, "El restaurante no atiende los domingos: elige un día de lunes a sábado")
    return rpc(
        "guardar_menu_dia",
        {"p_restaurante": u.restaurante_id, "p_fecha": m.fecha.isoformat(), "p_platos": sorted(set(m.plato_ids))},
    )
