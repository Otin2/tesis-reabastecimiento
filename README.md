# Tesis: agente conversacional de reabastecimiento

Diseño e implementación de un agente conversacional para la recomendación de reabastecimiento en pequeñas empresas comerciales. Caso real: un restaurante pequeño en Lima.

## Empieza aquí

- **[ESTADO.md](ESTADO.md)**: qué está hecho, qué falta, decisiones y el contrato de la API. Léelo primero si vas a continuar el trabajo.
- **[PLAN.md](PLAN.md)**: el plan original (stack, base de datos, motor, agente, criterios de terminado).

## Estructura

- `frontend/`: React + Vite, app móvil. **Terminado** y funcionando en modo demo.
- `api/`: FastAPI con las rutas del producto, agente Gemini y motor de pronóstico. Las pruebas automatizadas usan dobles de la base y de Gemini; **falta la verificación integral con las credenciales del entorno real**.
- `supabase/`: migraciones, seed de la cuenta demo y pruebas SQL de PostgreSQL. Las migraciones `0008` y `0009` deben aplicarse en el proyecto antes de probar el cierre diario y el menú planificado.

## Probar el frontend

```bash
cd frontend
npm install
npm run dev
```

Abre http://localhost:5173. Sin claves entra en modo demo: sirve cualquier correo y contraseña (por ejemplo `demo@demo.com` y `1234`).

## Probar la API

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt
cp .env.example .env        # completar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY
.venv/bin/uvicorn api.index:app --reload --port 8000   # docs en http://localhost:8000/api/docs
.venv/bin/python -m pytest -q tests
```

## Seguridad

Este repositorio es público. **Nunca subas claves** (`.env`, Supabase service role, Gemini). Ver la sección 11 de [ESTADO.md](ESTADO.md).
