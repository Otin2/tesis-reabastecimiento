"""Corre el banco de 50 consultas contra el chat real (Gemini) y guarda los resultados en CSV.

Uso (con la API corriendo en localhost:8000):
    export SUPABASE_URL=...  SUPABASE_ANON_KEY=...
    export EMAIL=demo@...  PASSWORD=...
    .venv/bin/python scripts/evaluar_agente.py scripts/banco_consultas.json docs/evidencia/resultados_agente.csv

Usa httpx (ya está en requirements.txt) en lugar de requests.

Mide: función correcta, rechazo de consultas fuera de tema y tiempo de respuesta.
Las cifras de cada respuesta se revisan a mano contra la app (columna 'cifras_ok' en el CSV).
"""
import csv, json, os, sys, time
import httpx as requests  # misma API que requests para lo que se usa aquí

API = os.environ.get("API_URL", "http://localhost:8000")
banco = json.load(open(sys.argv[1], encoding="utf-8"))
salida = sys.argv[2] if len(sys.argv) > 2 else "resultados_agente.csv"

# 1) Iniciar sesión en Supabase para obtener el token del usuario
r = requests.post(f"{os.environ['SUPABASE_URL']}/auth/v1/token?grant_type=password",
                  headers={"apikey": os.environ["SUPABASE_ANON_KEY"]},
                  json={"email": os.environ["EMAIL"], "password": os.environ["PASSWORD"]}, timeout=30)
r.raise_for_status()
token = r.json()["access_token"]
H = {"Authorization": f"Bearer {token}"}

# 2) Enviar cada consulta al chat
filas, ok_total, tiempos = [], 0, []
for n, item in enumerate(banco, 1):
    t0 = time.perf_counter()
    try:
        resp = requests.post(f"{API}/api/chat", headers=H, json={"texto": item["consulta"]}, timeout=60)
        dt = time.perf_counter() - t0
        data = resp.json() if resp.is_success else {"respuesta": f"HTTP {resp.status_code}", "funcion_usada": "error"}
    except Exception as e:
        dt, data = time.perf_counter() - t0, {"respuesta": str(e), "funcion_usada": "error"}
    ok = data.get("funcion_usada") == item["funcion_esperada"]
    ok_total += ok; tiempos.append(dt)
    filas.append({"n": n, "consulta": item["consulta"], "funcion_esperada": item["funcion_esperada"],
                  "funcion_usada": data.get("funcion_usada"), "funcion_ok": "✓" if ok else "✗",
                  "respuesta": data.get("respuesta", ""), "tiempo_s": round(dt, 2), "cifras_ok": ""})
    print(f"{'✓' if ok else '✗'} {dt:5.1f}s  {item['consulta']}  →  {data.get('funcion_usada')}")
    time.sleep(1)  # para no pasar el límite de la API gratuita

with open(salida, "w", newline="", encoding="utf-8") as f:
    w = csv.DictWriter(f, fieldnames=list(filas[0])); w.writeheader(); w.writerows(filas)

fuera = [x for x in filas if x["funcion_esperada"] == "fuera_de_tema"]
print(f"\nFunción correcta: {ok_total}/{len(filas)} ({100 * ok_total / len(filas):.1f} %)")
print(f"Fuera de tema rechazadas: {sum(x['funcion_ok'] == '✓' for x in fuera)}/{len(fuera)}")
print(f"Tiempo promedio: {sum(tiempos) / len(tiempos):.2f} s (máx. {max(tiempos):.2f} s)")
print(f"Guardado en {salida}. Revisa la columna 'cifras_ok' comparando cada cifra con la app.")
