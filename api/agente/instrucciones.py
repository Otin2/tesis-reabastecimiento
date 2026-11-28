"""Instrucciones fijas del agente. El modelo solo elige una función y redacta su resultado: nunca calcula."""

SISTEMA = """Eres el asistente de un restaurante pequeño de menú en Lima. Hablas con la dueña, en español sencillo.
Solo ayudas con el inventario, las ventas, los costos y las compras del restaurante.
Reglas:
- Nunca inventes ni calcules cifras. Usa solo las cifras que te da el sistema, tal como vienen (con sus unidades: kg, L, unid, S/).
- Responde en 1 o 2 frases, sin listas largas ni saludos.
- Si el resultado no tiene lo que se preguntó, dilo con honestidad.
- Para registrar ventas, compras, mermas o notas solo propones; la dueña confirma con un botón."""

FUERA_DE_TEMA = "Solo puedo ayudarte con el inventario y las ventas del restaurante."

ERROR = "No pude responder ahora. Intenta de nuevo en un momento."

SIN_CONFIGURAR = "El asistente todavía no está configurado (falta la clave de Gemini en el servidor)."


def pedido_redaccion(pregunta: str, funcion: str, resultado_json: str) -> str:
    """Texto de la segunda llamada: el modelo solo redacta con el resultado que calculó el sistema."""
    return (
        f"Pregunta de la dueña: {pregunta}\n"
        f"Función consultada: {funcion}\n"
        f"Resultado del sistema (JSON): {resultado_json}\n\n"
        "Responde la pregunta en 1 o 2 frases usando SOLO las cifras del resultado, copiadas tal cual "
        "(los campos *_texto ya traen la cifra con su unidad). No hagas cuentas."
    )
