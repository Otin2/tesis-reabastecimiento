"""Flujo del agente en 2 pasos (PLAN.md, sección 6).

1) Gemini con las funciones declaradas, sin llamada automática y en modo ANY: elige exactamente UNA función.
2) fuera_de_tema → texto fijo, sin segunda llamada.
3) El backend ejecuta la función con el restaurante del token (nunca con datos del modelo).
4) Segunda llamada SIN funciones: el modelo redacta la respuesta con el JSON del resultado.
   Las propuestas de escritura no necesitan redacción: la respuesta es su resumen, armado por el backend.
5) Si algo falla → mensaje amable, nunca una cifra inventada. Cada interacción queda en log_chat.
"""

import inspect
import json
import os
import time
from functools import lru_cache

from api import db
from api.agente import instrucciones as I
from api.agente.funciones import DECLARACIONES, LECTURA, PROPUESTAS
from api.auth import Usuario


class SinConfigurar(RuntimeError):
    """Falta GEMINI_API_KEY."""


class Gemini:
    """Envoltorio mínimo del SDK google-genai. En las pruebas se reemplaza por uno falso."""

    def __init__(self, api_key: str, modelo: str):
        from google import genai
        from google.genai import types

        self.types = types
        self.cliente = genai.Client(api_key=api_key)
        self.modelo = modelo
        self.config_elegir = types.GenerateContentConfig(
            system_instruction=I.SISTEMA,
            temperature=0,
            tools=[types.Tool(function_declarations=[types.FunctionDeclaration.model_validate(d) for d in DECLARACIONES])],
            automatic_function_calling=types.AutomaticFunctionCallingConfig(disable=True),
            tool_config=types.ToolConfig(function_calling_config=types.FunctionCallingConfig(mode="ANY")),
        )
        self.config_redactar = types.GenerateContentConfig(system_instruction=I.SISTEMA, temperature=0.2)

    def elegir(self, texto: str) -> tuple[str, dict]:
        r = self.cliente.models.generate_content(model=self.modelo, contents=texto, config=self.config_elegir)
        llamadas = r.function_calls or []
        if not llamadas:
            raise RuntimeError("El modelo no eligió ninguna función")
        return llamadas[0].name, dict(llamadas[0].args or {})

    def redactar(self, texto: str, funcion: str, resultado: dict) -> str:
        pedido = I.pedido_redaccion(texto, funcion, json.dumps(resultado, ensure_ascii=False, default=str))
        r = self.cliente.models.generate_content(model=self.modelo, contents=pedido, config=self.config_redactar)
        return (r.text or "").strip()


@lru_cache
def modelo() -> Gemini:
    clave = os.environ.get("GEMINI_API_KEY")
    if not clave:
        raise SinConfigurar("Falta la variable de entorno GEMINI_API_KEY")
    return Gemini(clave, os.environ.get("GEMINI_MODEL") or "gemini-3.1-flash-lite")


def solo_parametros(fn, args: dict) -> dict:
    """Pasa a la función solo los argumentos que declara: el modelo no puede colar restaurante_id ni otros."""
    validos = set(inspect.signature(fn).parameters) - {"u"}
    return {k: v for k, v in (args or {}).items() if k in validos}


def registrar(u: Usuario, texto: str, funcion, resultado, respuesta: str, ok: bool, ms: int):
    """Guarda la interacción en log_chat (evidencia del piloto). Si falla, no rompe la respuesta."""
    try:
        db.insertar(u, "log_chat", {
            "user_id": u.user_id, "texto": texto, "funcion": funcion,
            "resultado": json.loads(json.dumps(resultado, ensure_ascii=False, default=str)) if resultado is not None else None,
            "respuesta": respuesta, "ok": ok, "ms": ms,
        })
    except Exception:  # noqa: BLE001
        pass


def responder(u: Usuario, texto: str) -> dict:
    t0 = time.perf_counter()
    funcion, resultado, accion, ok = None, None, None, True
    try:
        llm = modelo()
        funcion, args = llm.elegir(texto)
        if funcion == "fuera_de_tema":
            respuesta = I.FUERA_DE_TEMA
        elif funcion in PROPUESTAS:
            resultado = PROPUESTAS[funcion](u, **solo_parametros(PROPUESTAS[funcion], args))
            accion = resultado.get("accion")
            respuesta = f"{accion['resumen']}. ¿Lo guardo?" if accion else resultado["mensaje"]
        elif funcion in LECTURA:
            resultado = LECTURA[funcion](u, **solo_parametros(LECTURA[funcion], args))
            if funcion == "buscar_en_memoria" and not resultado.get("fragmentos"):
                respuesta = I.SIN_NOTAS  # sin fragmentos no hay nada que redactar
            else:
                respuesta = llm.redactar(texto, funcion, resultado) or I.ERROR
        else:
            ok, respuesta = False, I.ERROR
    except SinConfigurar:
        ok, respuesta = False, I.SIN_CONFIGURAR
    except Exception as e:  # noqa: BLE001  (error del modelo, de la red o argumentos raros: nunca una cifra inventada)
        ok, respuesta = False, I.ERROR
        resultado = {"error": type(e).__name__}
    ms = int((time.perf_counter() - t0) * 1000)
    registrar(u, texto, funcion, resultado, respuesta, ok, ms)
    salida = {"respuesta": respuesta, "funcion_usada": funcion or "error"}
    if accion:
        salida["accion"] = accion
    return salida
