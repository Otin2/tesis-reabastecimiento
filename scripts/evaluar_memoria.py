"""Evalúa la búsqueda en la memoria del negocio: palabras vs vectorial vs híbrida.

Uso (después de scripts/cargar_memoria_demo.py, con las claves en .env):
    .venv/bin/python scripts/evaluar_memoria.py

Para cada consulta de datos/consultas_memoria.json se busca con los tres modos (un solo embedding de
la consulta para los tres) y se anota en qué puesto salió el documento esperado (top 10).
Métricas por modo:
  Hit@1  la respuesta correcta salió primera.
  Hit@3  salió entre las 3 primeras.
  MRR    promedio de 1/puesto (0 si no salió en el top 10).
Escribe docs/evidencia/resultados_memoria.csv y docs/evidencia/resumen_memoria.txt.
Las consultas están escritas con otras palabras que las notas: no son copias del texto.
"""

import csv
import json
import os
import sys
import time
from datetime import datetime
from pathlib import Path

RAIZ = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(RAIZ))

from dotenv import load_dotenv  # noqa: E402

load_dotenv(RAIZ / ".env")

from api import db  # noqa: E402
from api.auth import Usuario  # noqa: E402
from api.memoria import buscar as B  # noqa: E402
from api.memoria.embeddings import DIMENSION  # noqa: E402

TOP = 10
EVIDENCIA = RAIZ / "docs" / "evidencia"


def metricas(puestos: list) -> dict:
    n = len(puestos)
    return {
        "hit1": sum(1 for p in puestos if p == 1) / n,
        "hit3": sum(1 for p in puestos if p and p <= 3) / n,
        "mrr": sum(1 / p for p in puestos if p) / n,
    }


def esperado_id(esperado: dict, notas: dict, docs: list) -> int:
    """El documento esperado se resuelve en tiempo de ejecución (nunca ids fijos)."""
    if "nota" in esperado:
        texto = notas[esperado["nota"]]
        candidatos = [d for d in docs if d["tipo"] == "nota" and d["texto"] == texto]
    else:
        tipo, titulo = next(iter(esperado.items()))
        candidatos = [d for d in docs if d["tipo"] == tipo and d["titulo"] == titulo]
    if len(candidatos) != 1:
        sys.exit(f"No encuentro un único documento para {esperado}: ¿corriste cargar_memoria_demo.py?")
    return candidatos[0]["id"]


def main():
    rid = db.cliente().table("restaurantes").select("id").eq("nombre", "Restaurante Demo").execute().data[0]["id"]
    u = Usuario(user_id="script", restaurante_id=rid, rol="admin")
    notas = {n["clave"]: n["texto"] for n in json.loads((RAIZ / "datos" / "notas_demo.json").read_text(encoding="utf-8"))}
    consultas = json.loads((RAIZ / "datos" / "consultas_memoria.json").read_text(encoding="utf-8"))
    docs = db.leer(u, "documentos", "id,tipo,titulo,texto").execute().data

    filas, puestos = [], {m: [] for m in B.MODOS}
    for n, c in enumerate(consultas, 1):
        objetivo = esperado_id(c["esperado"], notas, docs)
        vector = B.vector_consulta(c["consulta"])
        linea = []
        for modo in B.MODOS:
            res = B.buscar_medido(u, c["consulta"], modo, TOP, vector)
            ids = [r["id"] for r in res["resultados"]]
            puesto = ids.index(objetivo) + 1 if objetivo in ids else None
            puestos[modo].append(puesto)
            top1 = res["resultados"][0] if res["resultados"] else {}
            filas.append({
                "n": n, "consulta": c["consulta"], "esperado": json.dumps(c["esperado"], ensure_ascii=False),
                "modo": modo, "puesto": puesto or "", "acierto_1": int(puesto == 1),
                "top1": (top1.get("texto") or "")[:90], "ms_base": res["ms"],
            })
            linea.append(f"{modo[:3]}={puesto or '-'}")
        print(f"{n:2d}. {c['consulta'][:55]:55s} {' '.join(linea)}")
        time.sleep(0.3)  # para no pasar el límite de la API gratuita

    EVIDENCIA.mkdir(parents=True, exist_ok=True)
    with open(EVIDENCIA / "resultados_memoria.csv", "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(filas[0]))
        w.writeheader()
        w.writerows(filas)

    modelo = os.environ.get("GEMINI_EMBED_MODEL") or "gemini-embedding-001"
    lineas = [
        "Evaluación de la memoria del negocio (búsqueda por palabras vs vectorial vs híbrida)",
        f"Fecha: {datetime.now():%Y-%m-%d %H:%M}",
        f"Restaurante: Restaurante Demo · documentos indexados: {len(docs)} · consultas: {len(consultas)}",
        f"Embeddings: {modelo}, {DIMENSION} dimensiones, normalizados (L2); índice HNSW coseno (pgvector)",
        "Híbrida: Reciprocal Rank Fusion (k = 60) de los 20 primeros de cada lista.",
        f"Se mira el top {TOP} de cada modo. MRR = promedio de 1/puesto (0 si no aparece).",
        "",
        f"{'Modo':10s} {'Hit@1':>6s} {'Hit@3':>6s} {'MRR':>6s}",
    ]
    for modo in B.MODOS:
        m = metricas(puestos[modo])
        lineas.append(f"{modo:10s} {m['hit1']:6.2f} {m['hit3']:6.2f} {m['mrr']:6.3f}")
    resumen = "\n".join(lineas) + "\n"
    (EVIDENCIA / "resumen_memoria.txt").write_text(resumen, encoding="utf-8")
    print("\n" + resumen)


if __name__ == "__main__":
    main()
