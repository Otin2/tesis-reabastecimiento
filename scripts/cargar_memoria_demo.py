"""Carga las notas de datos/notas_demo.json en el "Restaurante Demo" y reindexa su memoria (documentos).

Uso (desde la raíz del repo, con SUPABASE_URL, SUPABASE_SERVICE_ROLE_KEY y GEMINI_API_KEY en .env):
    .venv/bin/python scripts/cargar_memoria_demo.py

Idempotente: una nota cuyo texto ya existe en el restaurante no se vuelve a insertar, y el reindexado
hace upsert. SOLO toca el "Restaurante Demo" (nunca la cuenta real).
Ojo: supabase/seed_demo.sql vacía notas_negocio y documentos de la demo; después de recargar el seed
hay que volver a correr este script.
"""

import json
import sys
from datetime import datetime, time, timedelta, timezone
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RAIZ))

from dotenv import load_dotenv  # noqa: E402

load_dotenv(RAIZ / ".env")

from api import db  # noqa: E402
from api.auth import Usuario  # noqa: E402
from api.memoria import indexar  # noqa: E402


def restaurante_demo() -> str:
    filas = db.cliente().table("restaurantes").select("id").eq("nombre", "Restaurante Demo").execute().data
    if len(filas) != 1:
        sys.exit(f'Se esperaba exactamente un "Restaurante Demo" y hay {len(filas)}.')
    return filas[0]["id"]


LIMA = timezone(timedelta(hours=-5))
DIAS_ATRAS = 60  # las notas se reparten en los últimos dos meses, como si se hubieran ido anotando


def fechas_de_nota(i: int, total: int) -> dict:
    """La nota i (0 = la más antigua) queda en un día distinto, sin domingos, a una hora de trabajo.
    Es determinista: correr el script de nuevo deja las mismas fechas."""
    hoy = db.hoy_lima()
    dia = hoy - timedelta(days=round(DIAS_ATRAS * (total - 1 - i) / max(total - 1, 1)))
    if dia.weekday() == 6:
        dia -= timedelta(days=1)
    momento = datetime.combine(dia, time(9 + (i * 5) % 9, (i * 17) % 60), tzinfo=LIMA)
    return {"created_at": momento.isoformat(), "vigente_desde": dia.isoformat()}


def main():
    u = Usuario(user_id="script", restaurante_id=restaurante_demo(), rol="admin")
    notas = json.loads((RAIZ / "datos" / "notas_demo.json").read_text(encoding="utf-8"))
    existentes = {f["texto"]: f["id"] for f in db.leer(u, "notas_negocio", "id,texto").execute().data}
    nuevas = 0
    for i, n in enumerate(notas):
        fila = {"texto": n["texto"], "origen": "manual", **fechas_de_nota(i, len(notas))}
        if n["texto"] in existentes:  # ya estaba: solo se le acomoda la fecha
            db.cliente().table("notas_negocio").update(fila).eq("restaurante_id", u.restaurante_id) \
                .eq("id", existentes[n["texto"]]).execute()
        else:
            db.insertar(u, "notas_negocio", fila)
            nuevas += 1
    print(f"Notas nuevas: {nuevas} (ya estaban: {len(notas) - nuevas})")
    total = indexar.reindexar(u)
    por_tipo = {}
    for f in db.leer(u, "documentos", "tipo").execute().data:
        por_tipo[f["tipo"]] = por_tipo.get(f["tipo"], 0) + 1
    print(f"Documentos indexados: {total} {por_tipo}")


if __name__ == "__main__":
    main()
