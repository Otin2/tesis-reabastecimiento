# Evidencia de evaluación del agente

Evaluación ejecutada el 27 de noviembre de 2026 contra la API local, la base real de Supabase y `gemini-3.1-flash-lite`.

| Tipo de consulta | Correctas |
|---|---:|
| Stock de un insumo | 7/8 |
| Insumos por agotarse | 5/6 |
| Ventas por plato | 8/8 |
| Margen por plato | 5/6 |
| Pedido sugerido | 10/12 |
| Fuera de tema | 10/10 |
| **Total** | **45/50 (90.0 %)** |

- Tiempo promedio: 5.89 s.
- Tiempo máximo: 60.02 s (un timeout).
- Meta H3: al menos 85 %; alcanzada en esta ejecución.
- El detalle por consulta, respuesta y tiempo está en `resultados_agente.csv`.

Comando reproducible, con la API iniciada y las variables de `.env` cargadas:

```bash
.venv/bin/python scripts/evaluar_agente.py scripts/banco_consultas.json docs/evidencia/resultados_agente.csv
```
