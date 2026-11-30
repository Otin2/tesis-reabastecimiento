"""Asistente: /chat y confirmar o cancelar lo que el agente propuso."""

from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

from api import db
from api.agente import enrutador
from api.auth import Usuario, usuario_actual
from api.db import ErrorNegocio, leer, rpc
from api.memoria import indexar

router = APIRouter(prefix="/api")


class Mensaje(BaseModel):
    texto: str = Field(min_length=1, max_length=500)


@router.post("/chat")
def chat(m: Mensaje, u: Usuario = Depends(usuario_actual)):
    return enrutador.responder(u, m.texto.strip())


@router.post("/chat/acciones/{accion_id}/confirmar")
def confirmar(accion_id: UUID, u: Usuario = Depends(usuario_actual)):
    # Recién aquí se escribe en la base: la función SQL ejecuta lo propuesto en una transacción.
    r = rpc("confirmar_accion", {"p_restaurante": u.restaurante_id, "p_usuario": u.user_id, "p_accion": str(accion_id)})
    indexar_nota_confirmada(u, str(accion_id))
    return r


def indexar_nota_confirmada(u: Usuario, accion_id: str):
    """Si lo confirmado era una nota, la agrega a la memoria del negocio. Best-effort: la nota ya quedó
    guardada; si falla el embedding o la lectura, se completa con el próximo reindexado."""
    try:
        acc = leer(u, "acciones_pendientes", "id,tipo,payload").eq("id", accion_id).limit(1).execute().data
        if not acc or acc[0].get("tipo") != "nota":
            return
        texto = (acc[0].get("payload") or {}).get("texto")
        # confirmar_accion no devuelve el id de la nota: es la última del restaurante con ese texto.
        notas = (leer(u, "notas_negocio", "id,texto,created_at").eq("texto", texto)
                 .order("id", desc=True).limit(1).execute().data)
        if notas:
            indexar.indexar_nota(u, notas[0]["id"], notas[0]["texto"], notas[0].get("created_at"))
    except Exception:  # noqa: BLE001
        pass


@router.post("/chat/acciones/{accion_id}/cancelar")
def cancelar(accion_id: UUID, u: Usuario = Depends(usuario_actual)):
    filas = (
        db.cliente().table("acciones_pendientes")
        .update({"estado": "cancelada", "resuelta_at": datetime.now(timezone.utc).isoformat()})
        .eq("restaurante_id", u.restaurante_id).eq("user_id", u.user_id)
        .eq("id", str(accion_id)).eq("estado", "pendiente")
        .execute().data
    )
    if not filas:
        raise ErrorNegocio("La acción no existe o ya se resolvió")
    return {"ok": True}
