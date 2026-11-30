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


def main():
    u = Usuario(user_id="script", restaurante_id=restaurante_demo(), rol="admin")
    notas = json.loads((RAIZ / "datos" / "notas_demo.json").read_text(encoding="utf-8"))
    existentes = {f["texto"] for f in db.leer(u, "notas_negocio", "texto").execute().data}
    nuevas = [{"texto": n["texto"], "origen": "manual"} for n in notas if n["texto"] not in existentes]
    for fila in nuevas:
        db.insertar(u, "notas_negocio", fila)
    print(f"Notas nuevas: {len(nuevas)} (ya estaban: {len(notas) - len(nuevas)})")
    total = indexar.reindexar(u)
    por_tipo = {}
    for f in db.leer(u, "documentos", "tipo").execute().data:
        por_tipo[f["tipo"]] = por_tipo.get(f["tipo"], 0) + 1
    print(f"Documentos indexados: {total} {por_tipo}")


if __name__ == "__main__":
    main()
