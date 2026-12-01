# ESTADO DEL PROYECTO — traspaso completo

> Documento para quien continúe el trabajo (otra persona o otra cuenta de Claude Code).
> Léelo junto con [PLAN.md](PLAN.md): el plan dice **qué se quería construir**; este archivo dice **qué se hizo, qué cambió y qué falta**.
> Última actualización: 27 de noviembre de 2026 (cierre diario, agente Gemini y motor de pronóstico implementados localmente; migraciones `0008` y `0009` pendientes de aplicar y prueba integral pendiente).

---

## 1. Resumen en 30 segundos

- **Tesis:** "Diseño e implementación de un agente conversacional para la recomendación de reabastecimiento en pequeñas empresas comerciales". Caso real: el restaurante pequeño de la hermana del autor, en Lima.
- **Hecho:** el **frontend (React + Vite) está completo**, corre en **modo demo** con datos de ejemplo y no necesita backend. El **esquema SQL ya está aplicado y probado** en un proyecto de Supabase ("Tesis_Reabastecimiento").
- **Hecho también:** el seed de la cuenta demo (`supabase/seed_demo.sql`) y el alta automática de usuarios (migración 0003).
- **API (FastAPI):** hechas todas las rutas de la sección 7 salvo las tres de `/api/chat` (dependen del agente). 101 pruebas con base falsa (ver 5.4). Se comprobó en Supabase que todas las columnas que lee existen, pero **ninguna ruta se ha llamado con un token real**.
- **Falta:** probar la API contra Supabase con un token real; el chat, el motor de pronóstico y el agente con Gemini; probar el despliegue en Vercel; conectar el frontend y hacer el piloto de 4 semanas.
- **Siguiente paso recomendado:** poner `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` en `.env`, levantar la API y el frontend con las variables `VITE_SUPABASE_*`, entrar con la cuenta demo y recorrer todas las pantallas. Si los datos de la demo se ven viejos, ejecutar antes `supabase/refrescar_demo.sql`.

---

## 2. Cómo continuar con otra cuenta de Claude Code

1. Clona el repo y abre la carpeta `tesis/` en Claude Code.
2. Pega este mensaje de arranque:

   > Lee `PLAN.md` y `ESTADO.md` completos antes de tocar nada. El frontend ya está hecho (modo demo). Vamos a construir el backend. El esquema de Supabase ya está aplicado y probado (migraciones en `supabase/migrations/`, prueba en `supabase/tests/prueba_esquema.sql`). Sigue el orden de la sección 8 de `ESTADO.md`: seed, API, motor, agente. Respeta las reglas de la sección 3. Los commits NO deben llevar `Co-Authored-By`.

3. Nada de claves en el repositorio (ver sección 11). Cada persona usa sus propias claves en un `.env` local.

---

## 3. Reglas y decisiones que NO se deben romper

| Regla | Por qué |
|---|---|
| **La IA nunca calcula.** Todas las cifras salen de SQL o del motor en Python. El LLM solo elige qué función ejecutar y redacta el resultado. | Principio central de la tesis y evita cifras inventadas. |
| **El LLM nunca escribe directo en la base de datos.** Propone una acción, el usuario la **confirma con un botón** y recién entonces el backend la ejecuta. | Seguridad y confianza. Es una ampliación del plan original (el plan solo tenía funciones de lectura). |
| **Todo se guarda en unidad base** (`g`, `ml`, `unid`). Costos en S/ por unidad base. kg y L solo se ven en pantalla. | Evita errores de conversión. |
| **Solo el backend escribe** en la base de datos (service role). El usuario autenticado solo **lee** su restaurante (RLS). `restaurante_id` sale siempre del token validado, nunca del body ni del LLM. | Multiempresa segura. |
| **Sin entrada por voz.** El agente recibe solo texto. | El plan lo descartó y el autor lo confirmó. |
| **Sin WhatsApp bot, sin apps nativas, sin fine-tuning.** (Compartir un PDF por WhatsApp desde el celular sí está permitido.) | Fuera de alcance. |
| **RAG solo en la rama `tec-emergentes/bd-vectorial`** (curso Tecnologías Emergentes): memoria del negocio con pgvector (migración 0010, tabla `documentos`, búsqueda palabras / vectorial / híbrida, `/memoria`). Solo aporta contexto escrito; las cifras siguen viniendo de SQL y del motor. Evaluación en `docs/evidencia/resumen_memoria.txt`. | No es parte del alcance de la tesis. |
| **El stock no se edita a mano:** sale de un libro de movimientos (`movimientos_inventario`) mantenido por triggers. | Auditoría y base limpia para el pronóstico. |
| **Los commits van a nombre del autor, sin `Co-Authored-By` ni mención de Claude.** | Pedido explícito del autor. |
| **Frontend en JavaScript (no TypeScript)**, textos de la interfaz en español. | Decisión tomada al empezar. |

### Una sola base de datos, varias cuentas (multiempresa)

La base ("Tesis_Reabastecimiento" en Supabase) es **multiempresa**: cada cuenta de usuario pertenece a un restaurante (`perfiles.restaurante_id`) y solo ve los datos de ese restaurante (RLS). Así dos cuentas ven datos distintos con la misma app y la misma base:

| Cuenta | Restaurante | Datos |
|---|---|---|
| **Demo** (clases, amigos) | "Restaurante Demo" | **Inventados**, cargados con `supabase/seed_demo.sql` (8 semanas de ventas, compras, mermas, gastos...). |
| **Real** (la hermana) | el suyo | **Vacío**: ella lo va llenando poco a poco con sus datos reales (insumos, recetas, ventas). |

Reglas:
- `seed_demo.sql` **solo** crea el "Restaurante Demo"; no toca ningún otro restaurante. Nunca se carga en la cuenta real.
- El restaurante de la hermana y su usuario se crean aparte (usuario en Supabase Auth + fila en `perfiles`). Se llena desde la propia app (Insumos, Menú y recetas, Vender...) o importando el CSV de insumos.
- **Alta automática (migración 0003):** al crear un usuario en Supabase → Authentication → Users → Add user (con "Auto Confirm User"), un trigger le crea su perfil solo. Un correo que **empiece con `demo`** entra al "Restaurante Demo"; cualquier otro correo recibe un **restaurante propio y vacío** ("Restaurante de <usuario>"), que se puede renombrar con un `update` en `restaurantes`. Conviene **desactivar el registro abierto** (Authentication → Sign In / Providers → apagar "Allow new users to sign up") para que solo existan las cuentas que se crean a mano.
- El frontend con `VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY` usa la base real; **sin** esas variables funciona en modo demo con datos de `mock.js` (sin base de datos). Ambos modos usan el mismo código.
- Para desplegar en Vercel (frontend y API en un solo proyecto): ver los pasos en la sección 8.2. Se usa el `vercel.json` de la raíz del repo (`frontend/vercel.json` se conserva para poder desplegar solo el frontend con Root Directory = `frontend`); **no se ha probado en un despliegue real**.
- Nota para la API: la vista `gastos_por_dia` reparte un gasto mensual entre **todos** los días del mes (incluidos los futuros). Al sumar un periodo hay que filtrar entre dos fechas (`dia > inicio and dia <= fin`).

**Pendiente (decisión de arquitectura):** para que la app use la base de datos hoy hay que tener una capa que lea y escriba. Opciones: (a) funciones SQL (RPC) + `supabase-js` desde el frontend, sin servidor Python, y dejar FastAPI solo para el motor y el agente con Gemini; (b) FastAPI para todo, como dice el PLAN. **Ojo con (a):** las funciones de escritura reciben `p_restaurante` como parámetro, así que no basta con darles permiso a los usuarios (podrían escribir en otro restaurante); harían falta versiones que tomen el restaurante de `auth.uid()`.

### Decisiones de producto tomadas durante el desarrollo

- **Se eliminó la pantalla "Pedido sugerido"** del plan. Razón: la app no "manda a comprar". Se reemplazó por una **lista de compras** que se puede editar, tachar, descargar en PDF y compartir.
- **"Ganancia real" = tres números:** ventas, ganancia bruta (ventas − insumos) y ganancia neta (− servicios, sueldos, alquiler, etc.). Los gastos mensuales se **reparten por día** (en una semana cuenta 7/30 de cada uno).
- **Costo real de insumos** = lo que sale por receta + mermas + uso propio, valorizados.
- **Vida útil de insumos: versión simple.** Se calcula con la fecha de la **última compra** + `vida_util_dias`. No hay control por lotes.
- **Insumos de "uso general"** (servilletas, bolsas): no entran en recetas, no llevan stock ni alertas, solo aparecen en la lista de compras cuando se agregan. **Su regla de reposición (por venta o cada cierto tiempo) se dejó para después.**
- **La lista de compras es de insumos del catálogo**, no texto libre. Si no existe, se crea en el mismo flujo.
- **El agente se justifica** por lo que una pantalla no hace: registrar por texto, dar contexto al motor ("el sábado hay un cumpleaños"), explicar el porqué de una recomendación, preguntas libres y simulaciones.

---

## 4. Cómo correr el frontend (modo demo)

```bash
cd frontend
npm install
npm run dev        # http://localhost:5173
```

- Sin variables de entorno, la app entra en **modo demo**: el login acepta cualquier correo y contraseña (ej. `demo@demo.com` / `1234`) y todos los datos viven en memoria (`src/lib/mock.js`). Al recargar la página vuelven al inicio.
- Para conectar a Supabase: copia `frontend/.env.example` a `frontend/.env` y completa `VITE_SUPABASE_URL` y `VITE_SUPABASE_ANON_KEY`. Con esas variables el login usa Supabase Auth y las llamadas van a `/api/*` (Vite las redirige a `http://localhost:8000`, ver `vite.config.js`).
- Para probar en el celular (mismo wifi): usar la URL "Network" que imprime Vite.
- Compilar: `npm run build`.
- El modo oscuro sigue el tema del sistema o se elige en Más → Ajustes.

---

## 5. Qué está hecho

### 5.1 Frontend (React + Vite, mobile-first, 390 px)

Navegación inferior: **Inicio · Vender · Asistente · Ganancias · Más**.

| Pantalla | Ruta | Qué hace |
|---|---|---|
| Login | (sin sesión) | Supabase Auth; en demo acepta cualquier dato. |
| Inicio | `/` | Platos y total de hoy (enlaza a ventas), insumos por agotarse con "alcanza X días", insumos por vencer, botón "Registrar venta", botón "Generar lista de compras". |
| Registrar venta | `/vender` | Buscador, filtros por categoría, grilla con − / +, **método de pago** (efectivo, Yape/Plin, tarjeta), **mesa o para llevar**, total y guardar. Tras guardar hay **Deshacer** durante 8 s. |
| Asistente | `/asistente` | Chat con chips de sugerencia. **Tarjetas de confirmación** (Confirmar / Cancelar) cuando el agente propone registrar una venta, compra, merma, uso propio o nota. |
| Ganancias | `/ganancias` | Selector de periodo (esta semana, pasada, antepasada, mes). Número grande de ganancia neta con **casillas por renglón y por grupo** que suman o restan en vivo ("¿Qué restas?"), barra de colores, comparación con el periodo anterior, barras por día/semana, lista por plato (ordenable por margen, más o menos vendidos) con el costo de cada insumo. |
| Lista de compras | `/lista` | Cantidades sugeridas editables (− / +), tachar lo comprado, **buscador de insumos** para agregar productos, crear insumo nuevo en el mismo flujo, **PDF** (jsPDF, carga diferida) y **Compartir** (menú del celular o WhatsApp Web). Guarda estado por día en `localStorage`. |
| Ya compré | `/lista/comprar` | Registra cantidad real y precio pagado; sube el stock y actualiza el costo (último precio). Saca lo comprado de la lista. |
| Más | `/mas` | Enlaces a las pantallas de gestión. |
| Ventas de hoy | `/ventas` | Lista de ventas, **anular** (devuelve insumos), **cierre de caja** por método de pago. |
| Menú y recetas | `/menu`, `/menu/:id` | Crear y editar platos, receta insumo por insumo con costo y margen en vivo, activar/desactivar platos del día. |
| Insumos y stock | `/insumos` | Lista con nivel y días de stock; **contar stock**, **merma**, **uso propio**; crear insumo; **importar CSV** (con plantilla descargable). |
| Gastos | `/gastos` | Gastos fijos (cada mes) y puntuales por categoría (alquiler, servicios, sueldos, otros); editar montos. Alimentan la ganancia neta. |
| Ajustes | `/ajustes` | Nombre del restaurante, tema (sistema/claro/oscuro), alertas en Inicio, borrar datos locales, cerrar sesión. |

Otros detalles: instalable como app (manifest + íconos, **sin modo sin conexión**), tokens de diseño del Figma en `src/styles/tokens.css`, fuente Inter (se registró como excepción del detector de diseño porque el plan la exige).

### 5.2 Esquema SQL (aplicado y probado en Supabase)

Migraciones en `supabase/migrations/`: `0001_esquema_inicial.sql`, `0002_mover_mi_restaurante_a_schema_private.sql` (la función de RLS vive en el schema `private`, que la API no expone), `0003_alta_automatica_de_usuarios.sql`, `0004_funciones_y_vistas_para_la_api.sql`, `0005_completar_funciones_de_la_api.sql` y `0006_correcciones_de_la_revision.sql` y `0007_insumos_sin_punto_de_aviso.sql`. Todas están aplicadas en el proyecto "Tesis_Reabastecimiento" y el asesor de seguridad de Supabase quedó **sin avisos**. Contenido:

- **Tablas:** `restaurantes`, `perfiles` (rol admin/empleado), `proveedores`, `insumos` (con `en_recetas` y `vida_util_dias`), `platos`, `recetas`, `ventas` (método de pago, tipo, estado activa/anulada), `venta_detalle`, `compras` (con `vence_el`), `movimientos_inventario` (libro de movimientos), `gastos_fijos`, `gastos`, `notas_negocio`, `acciones_pendientes`, `log_chat`, `lista_compras_eventos`.
- **Triggers:** todo movimiento actualiza el stock; una venta descuenta los insumos de su receta; una compra suma stock, actualiza `costo_unitario` y calcula `vence_el`; anular una venta crea movimientos inversos.
- **Función:** `generar_gastos_mes(restaurante, mes)` crea los gastos del mes desde las plantillas, sin duplicar.
- **Vistas** (con `security_invoker`): `margen_por_plato`, `insumos_por_agotarse`, `consumo_diario_insumo` (entrada del motor), `ventas_por_plato_dia`, `ganancia_por_dia`, `gastos_por_dia` (reparto por día), `perdidas_por_dia`, `insumos_por_vencer`, `resumen_hoy`.
- **RLS:** activado en todo; los usuarios solo pueden `select` lo de su restaurante. Sin políticas de escritura (solo escribe el backend). Las funciones de trigger y `generar_gastos_mes` no se pueden llamar desde la API pública.
- **Funciones para el backend (migración 0004).** Cada escritura es **una transacción en la base**; el backend solo las llama con la *service role* (están bloqueadas para usuarios y público). Los precios salen de la tabla `platos`, nunca del cliente:
  `registrar_venta(restaurante, usuario, items, metodo, tipo, mesa)`, `anular_venta(restaurante, venta, motivo)`, `registrar_compra(restaurante, usuario, lineas, proveedor?)`, `ajustar_stock(restaurante, usuario, insumo, tipo, cantidad, motivo?)`, `confirmar_accion(restaurante, usuario, accion)` (ejecuta lo que el agente propuso: venta, compra, merma, uso propio o nota). Se llaman con `supabase.rpc(...)`.
- **Funciones de la migración 0005** (también solo para el backend): `guardar_plato(restaurante, plato?, nombre, categoria, precio, activo, receta)` (plato + receta en una transacción; `receta = null` no la toca), `crear_insumo(restaurante, usuario, datos)` (el stock inicial entra como movimiento `ajuste`), `importar_insumos(restaurante, usuario, lista)` (todo o nada; omite nombres repetidos), `crear_gasto`, `actualizar_gasto`, `quitar_gasto`.
  - **Gastos:** en la base hay plantillas (`gastos_fijos`) y gastos del mes (`gastos`); la app ve una lista única (`gastos_lista`) cuyos **ids son texto**: `f12` = plantilla, `g45` = gasto puntual del mes. Se pasan tal cual a `actualizar_gasto` / `quitar_gasto`. Editar un fijo cambia la plantilla y el gasto de este mes (los meses pasados no se tocan).
  - **Vistas:** `ventas_hoy` (ventas de hoy en hora de Lima con `items` en JSON) e `insumos_por_vencer` (su `estado` ya es el texto que muestra la app: "Vence mañana").
- **Integridad entre restaurantes (0004):** triggers `check_tenant` impiden que una receta, un detalle de venta, una compra o un movimiento mezclen datos de restaurantes distintos, aunque el backend se equivoque.
- **Vistas nuevas (0004):** `insumos_resumen` (nivel y "alcanza X días" = stock ÷ uso diario de los últimos 28 días; los de uso general salen sin stock), `uso_diario_insumo` y `lista_compras_sugerida` (fase 1 del PLAN: punto de reorden × 2 − stock, redondeado a la presentación). Con esto la API solo lee; no calcula.
- **Pruebas:** `supabase/tests/prueba_esquema.sql` verifica margen del lomo, descuento de stock al vender, anular, compra, vencimiento, mermas, gastos prorrateados y aislamiento entre restaurantes. Todas pasaron el 9-nov-2026. Las funciones de las migraciones 0004–0006 tienen su prueba en `supabase/tests/prueba_funciones.sql` (validaciones, doble anulación, otro restaurante, el agente confirmando una acción, gastos, y que un usuario normal no pueda llamarlas); se corrió el 16-nov-2026 con los resultados esperados. `supabase/tests/prueba_aislamiento.sql` comprueba el aislamiento entre dos restaurantes con datos completos (0 fallas el 16-nov-2026). Ninguna prueba deja datos (terminan con una excepción a propósito que deshace todo).
- **Correcciones de la migración 0006 (revisión del 16-nov-2026):** `consumo_diario_insumo` sale del libro de movimientos (editar una receta ya no cambia el consumo pasado); `uso_diario_insumo` divide entre los días que el restaurante lleva vendiendo (máximo 28), así "alcanza X días" no sale inflado en las primeras semanas de una cuenta nueva; `gastos.fecha` y `notas_negocio.vigente_desde` usan la fecha de Lima; `crear_insumo` redondea una vida útil con decimales; `ajustar_stock` da error si se registra una merma o uso propio sin stock.
- **Migración 0007 (16-nov-2026):** un insumo con punto de aviso 0 ya no sale como "Crítico" ni entra a la lista de compras con cantidad 0 (`insumos_por_agotarse`, `insumos_resumen`); `registrar_compra` rechaza un proveedor de otro restaurante (hueco que encontró `prueba_aislamiento.sql`).
- **Prueba de referencia obligatoria:** lomo saltado → costo **S/ 9.29**, ganancia **S/ 12.71**, margen **57.8 %** (carne 200 g a S/ 35/kg, papa 250 g a 3.20/kg, arroz 150 g a 4.50/kg, tomate 80 g a 4.00/kg, aceite 30 ml a 9.00/L, cebolla 80 g a 2.80/kg).

### 5.4 API (FastAPI) — primera parte (15-nov-2026)

```bash
python3 -m venv .venv && .venv/bin/pip install -r requirements-dev.txt   # requirements.txt = producción (lo que instala Vercel); requirements-dev.txt = + pytest
cp .env.example .env        # completar SUPABASE_URL y SUPABASE_SERVICE_ROLE_KEY
.venv/bin/uvicorn api.index:app --reload --port 8000   # docs en http://localhost:8000/api/docs
.venv/bin/python -m pytest -q tests
```

- `api/index.py`: app, `/api/health` y manejo de errores (un `raise exception` de la base → 400 con el mensaje; falta de variable → 500).
- `api/db.py`: cliente con service role creado al primer uso. **Toda lectura pasa por `leer(usuario, tabla)`, que filtra por `restaurante_id`**, porque la service role salta el RLS y las vistas devolverían todos los restaurantes. Escrituras con `rpc(funcion, params)`.
- `api/auth.py`: dependencia `usuario_actual`. Valida el token con `GET /auth/v1/user` por HTTP (no con `cliente().auth`, para no tocar la sesión del cliente compartido) y busca `perfiles` → `restaurante_id`, `rol`. Sin token o token inválido → 401; sin perfil → 403.
- `api/rutas/ventas.py`: `/resumen` (`por_agotarse` sale de `insumos_resumen`, que sí trae `dias_restantes`; Crítico primero), `/platos`, `POST /ventas` (`registrar_venta`), `/ventas/hoy`, `POST /ventas/{id}/anular`. Rutas `def` (no `async`) porque el cliente de Supabase bloquea.
- `tests/`: 101 pruebas con base falsa (401, 403, filtro por restaurante en cada lectura, validación de cuerpos, que el `restaurante_id` del body se ignore, error de la base → 400, y los números de ganancias con un caso calculado a mano).
- Rutas nuevas (16-nov): `api/rutas/insumos.py` (insumos, importar, ajuste, compras), `menu.py`, `gastos.py`, `ganancias.py` (periodo y periodo anterior; si una consulta llega al tope de 1000 filas de Supabase, parte el rango) y `lista.py` (lista sugerida y eventos). **Faltan** `POST /api/chat` y confirmar/cancelar acciones: van con el agente (8.4).
- **Verificado:** las pruebas pasan; la API arranca y responde `/api/health`; con SQL de solo lectura se comprobó en Supabase que las columnas usadas existen y que los números llegan como números.
- **No verificado:** ninguna ruta con token se ha llamado contra Supabase real (no hay `.env` con la service role en el equipo). Sí se comprobó por SQL que existen todas las tablas, vistas y columnas que la API lee.
- Los datos de `seed_demo.sql` envejecen (sus fechas son relativas al día en que se cargó). Para ponerlos al día: `supabase/refrescar_demo.sql`.
- Ya hay 2 filas en `perfiles` en la base (revisado el 15-nov), aunque la casilla de 8.1 seguía sin marcar; confirmar qué cuentas son.

### 5.3 Verificación hecha

- `npm run build` pasa sin errores.
- La lógica de `mock.js` se probó con scripts (venta descuenta stock, anular lo devuelve, compra sube stock, CSV se importa, frases del agente se interpretan, reportes por periodo).
- Se revisó en el navegador a 375 px: Inicio, Ganancias, Asistente y el editor de platos (en modo oscuro).

---

## 6. Qué NO está verificado

- El flujo completo con un usuario real de Supabase Auth.
- El despliegue en Vercel: `vercel.json` está escrito según la documentación (Vercel Services, en Beta), **sin probar en un despliegue real** (ver 8.2).
- Los avisos del asesor de seguridad de Supabase: el 16-nov queda uno solo, "Leaked Password Protection Disabled" (se activa en Authentication → Passwords; no viene de las migraciones).
- Que el registro abierto esté apagado en Supabase (Authentication → Sign In / Providers). Si está encendido, cualquiera puede crear una cuenta, y un correo que empiece con `demo` entra como admin al Restaurante Demo.
- **Descargar PDF y Compartir** en un celular real (el menú nativo de compartir depende del dispositivo).
- Visualmente: Gastos, Insumos, Ventas de hoy, Lista de compras, Ya compré y Menú (la lista) no se vieron en pantalla; solo se probó su lógica.
- **Modo claro:** se revisó poco; la mayor parte de la revisión visual fue en modo oscuro.
- Que el login real de Supabase funcione (nunca se probó, solo el modo demo).

---

## 7. Contrato de la API que el frontend ya espera

Todas las rutas (salvo `/api/health`) llevan `Authorization: Bearer <token de Supabase>`. El backend debe responder **JSON** con estas formas (están implementadas con datos de ejemplo en `frontend/src/lib/mock.js`; úsalo como referencia de campos). Cantidades **siempre en unidad base**.

| Método y ruta | Cuerpo / parámetros | Devuelve |
|---|---|---|
| `GET /api/health` | — | `{ok: true}` |
| `GET /api/resumen` | — | `{platos, total, por_agotarse:[insumo+nivel+dias_restantes], por_vencer:[{insumo_id,nombre,unidad,stock,dias_restantes,estado}]}` |
| `GET /api/platos` | — | `[{id,nombre,categoria,precio}]` solo activos |
| `POST /api/ventas` | `{items:[{plato_id,cantidad}], metodo_pago:'efectivo'\|'yape_plin'\|'tarjeta', tipo:'mesa'\|'llevar', mesa}` | `{ok,id,total}` |
| `GET /api/ventas/hoy` | — | `[{id,fecha,tipo,mesa,metodo_pago,items:[{plato_id,nombre,cantidad,precio_unitario}],total,estado}]` |
| `POST /api/ventas/{id}/anular` | `{motivo}` | `{ok}` |
| `GET /api/menu` | — | `[{id,nombre,categoria,precio,activo,costo,ganancia,margen_pct,receta:[{insumo_id,cantidad}]}]` |
| `POST /api/menu` · `PUT /api/menu/{id}` | `{id?,nombre,categoria,precio,activo,receta:[{insumo_id,cantidad}]}` | `{ok,id}` |
| `GET /api/insumos` | — | `[{id,nombre,unidad,stock,punto_reorden,presentacion_compra,costo_unitario,en_recetas,vida_util_dias,nivel,dias_restantes}]` |
| `POST /api/insumos` | `{nombre,unidad,en_recetas,costo_unitario,presentacion_compra,stock?,punto_reorden?,vida_util_dias?}` | el insumo creado |
| `POST /api/insumos/importar` | `{insumos:[...igual que arriba]}` | `{creados,omitidos}` |
| `POST /api/insumos/{id}/ajuste` | `{insumo_id,tipo:'ajuste'\|'merma'\|'consumo_propio',cantidad,motivo?}` (`ajuste`: cantidad = stock contado; los otros: lo que sale) | `{ok,stock}` |
| `POST /api/compras` | `{lineas:[{insumo_id,cantidad,costo_total}]}` | `{ok}` |
| `GET /api/lista-compras` | — | `{fecha,costo_total,lineas:[{insumo_id,nombre,unidad,nivel,stock,dias_restantes,cantidad,presentacion_compra,costo_unitario,costo_estimado}]}` |
| `POST /api/lista-compras/eventos` | `{tipo,...detalle}` con tipo `generada\|pdf\|compartida\|marcada\|ajustada\|extra_agregada\|insumo_creado\|comprada` | `{ok}` (evidencia del piloto) |
| `GET /api/ganancias?periodo=` | `semana\|semana_pasada\|semana_antepasada\|mes` | `{platos:[{id,nombre,precio,costo,ganancia,margen_pct,vendidos,ventas_total,ganancia_total,receta:[{insumo_id,insumo,cantidad,unidad,precio_unitario,costo}]}], resumen:{etiqueta,previo,dias,barras_titulo,ventas,costo,ganancia,margen_pct,costos:[{id,grupo,nombre,monto}],barras:[{etiqueta,ganancia}],anterior:{ventas,neta}}}` |
| `GET/POST /api/gastos` · `PUT/DELETE /api/gastos/{id}` | `{nombre,categoria:'alquiler'\|'servicios'\|'sueldos'\|'otros',monto,fijo}` | `[{id,nombre,categoria,monto,fijo}]` / `{ok}` |
| `POST /api/chat` | `{texto}` | `{respuesta,funcion_usada,accion?:{id,tipo,resumen}}` |
| `POST /api/chat/acciones/{id}/confirmar` | `{metodo_pago?,tipo?}` (solo ventas; se eligen en la tarjeta del chat) | `{ok,mensaje,venta_id?}` (aquí recién se escribe en la base; `venta_id` permite "Deshacer" con `/ventas/{id}/anular`). **Pendiente en la base:** `confirmar_accion` hoy no recibe pago/tipo ni devuelve `venta_id`. |
| `POST /api/chat/acciones/{id}/cancelar` | — | `{ok}` |

Notas:
- `costos[].grupo` ∈ `Insumos | Servicios | Sueldos | Alquiler | Otros`. El renglón "Insumos de lo vendido" y "Mermas y uso propio" salen de SQL; los demás, de `gastos_por_dia` sumada en el rango.
- Si el backend cambia un nombre de campo, hay que ajustar el frontend (los componentes leen esos nombres tal cual).
- Todo cliente debe filtrar por el `restaurante_id` del token, nunca por uno recibido.
- **Diferencias de la API ya construida con la tabla de arriba (16-nov-2026):** los ids de gastos son texto (`f12` plantilla, `g45` puntual); `PUT /api/gastos/{id}` solo cambia el monto; en `POST /api/insumos/{id}/ajuste` el insumo sale de la URL (el `insumo_id` del cuerpo se ignora); `POST /api/compras` devuelve `{ok, lineas}`; `POST /api/insumos` devuelve además `restaurante_id`, `activo` y `proveedor_id`; en ganancias, `costos[].id` de un gasto es `g<id del gasto del mes>` y un gasto mensual se reparte entre los días reales del mes (28–31), no entre 30. La semana en curso llega hasta hoy y se compara con la semana anterior completa.
- **Errores:** cuando una función de la base rechaza algo ("La venta ya está anulada", "No hay stock de este insumo para descontar"), el backend debe responder 400 con `{"detail": "<ese mensaje>"}`. El frontend muestra ese texto tal cual (`motivoDe` en `lib/api.js`); si no llega, muestra un mensaje genérico.

---

## 8. Qué falta, en orden

### 8.1 Base de datos (Supabase)
- [x] Crear el proyecto de Supabase ("Tesis_Reabastecimiento").
- [x] Aplicar el esquema (`0001` y `0002`) sin errores.
- [x] Seed de la cuenta demo (`supabase/seed_demo.sql`, ya cargado en la base): 6 platos, 13 insumos, recetas, ~770 ventas en 8 semanas, compras, mermas, gastos y una nota. Varios insumos quedan bajo su punto de aviso y dos por vencer.
- [x] **Aislamiento entre dos restaurantes con datos completos:** `supabase/tests/prueba_aislamiento.sql` (crea dos restaurantes dentro de la prueba; no hace falta un segundo restaurante en el seed). Corrida el 16-nov-2026: 0 fallas, 149 intentos bloqueados, cada usuario ve solo lo suyo en las 16 tablas y 14 vistas, `anon` no ve nada.
- [x] Tests SQL (`supabase/tests/prueba_esquema.sql`): margen del lomo, venta, anular, compra, vencimiento, mermas, gastos, aislamiento. Falta agregar casos del segundo restaurante.
- [x] Migraciones `0006` y `0007` aplicadas el 16-nov-2026; `prueba_esquema.sql`, `prueba_funciones.sql` y `prueba_aislamiento.sql` corridas con los resultados esperados.
- [x] `supabase/refrescar_demo.sql`: deja la demo "como recién cargada" (mueve las fechas del Restaurante Demo hasta hoy, sin tocar el stock). Ejecutado el 16-nov-2026; se puede repetir cualquier día.
- [x] Perfil de cada usuario: lo crea solo la migración 0003 al dar de alta el usuario en Supabase Auth (Add user).
- [ ] Crear en Supabase Auth la cuenta demo y la cuenta real, y confirmar que el registro abierto está apagado.

### 8.2 API (FastAPI) — `api/`
Estructura del PLAN: `index.py`, `db.py`, `auth.py` (valida JWT y obtiene `restaurante_id`), `agente/`, `motor/`.
- [x] Todas las rutas de la sección 7 salvo las tres de `/api/chat` (van con el agente, 8.4). **Escribir = llamar a las funciones de la sección 5.2; leer = consultar las vistas.** Guía: `POST /api/ventas` → `registrar_venta`; `POST /api/ventas/{id}/anular` → `anular_venta`; `POST /api/compras` → `registrar_compra`; `POST /api/insumos/{id}/ajuste` → `ajustar_stock`; `POST /api/chat/acciones/{id}/confirmar` → `confirmar_accion`; `POST /api/insumos` → `crear_insumo`; `POST /api/insumos/importar` → `importar_insumos`; `POST /api/menu` y `PUT /api/menu/{id}` → `guardar_plato`; `GET /api/menu` → `margen_por_plato` + `recetas`; `GET /api/ventas/hoy` → `ventas_hoy`; `GET /api/gastos` → `gastos_lista`; `POST /api/gastos` → `crear_gasto`; `PUT /api/gastos/{id}` → `actualizar_gasto`; `DELETE /api/gastos/{id}` → `quitar_gasto`; `GET /api/insumos` → `insumos_resumen`; `GET /api/lista-compras` → `lista_compras_sugerida`; `GET /api/resumen` → `resumen_hoy` + `insumos_por_agotarse` + `insumos_por_vencer`; `GET /api/ganancias` → `ganancia_por_dia`, `ventas_por_plato_dia`, `perdidas_por_dia`, `gastos_por_dia` (filtrando entre dos fechas).
- [x] `health`, `auth`, `platos`, `ventas` (registrar, hoy, anular) y `resumen` (ver 5.4; probadas con base falsa).
- [ ] Probarlas contra Supabase con un token real de la cuenta demo.
- [x] Insumos y compras, menú, gastos, ganancias y lista de compras (16-nov). Falta el chat.
- [x] **Antes de las rutas de gastos y ganancias:** llamar a `generar_gastos_mes(restaurante, hoy)` (es idempotente) al pedir `GET /api/gastos` y `GET /api/ganancias`, para que los gastos fijos del mes existan aunque nadie los haya creado.
- [x] **`GET /api/ganancias`** se arma en el backend con las vistas (`ventas_por_plato_dia`, `margen_por_plato`, `ganancia_por_dia`, `perdidas_por_dia`, `gastos_por_dia`) para el periodo y el anterior. Los renglones de `costos` son: "Insumos de lo vendido" (costo de `ganancia_por_dia`), "Mermas y uso propio" (`perdidas_por_dia`) y un renglón por gasto (`gastos_por_dia`, sumado por `gasto_id` entre las dos fechas). La etiqueta y el título del periodo ("esta semana", "Por día"...) los pone el backend.
- [x] **Autenticación:** validar el JWT del usuario (con `supabase.auth.get_user(token)` o con las claves públicas del proyecto) y buscar `perfiles` por `user_id` con la service role para obtener `restaurante_id` y `rol`. Llamar a las funciones con `supabase.rpc('nombre', {...})`; los parámetros se llaman `p_restaurante`, `p_usuario`, etc.
- [ ] **Vercel — configuración escrita (16-nov-2026), SIN probar en un despliegue real.** Según la documentación vigente de Vercel, la forma de poner una API FastAPI y una SPA en un mismo proyecto es **Vercel Services** (https://vercel.com/docs/services, **Beta, disponible en todos los planes** incluido Hobby). El `vercel.json` de la raíz declara dos servicios: `frontend` (`root: frontend/`, con su propio reemplazo a `/index.html` para que `/ganancias` funcione al recargar) y `api` (`root: .`, `framework: fastapi`, `entrypoint: api.index:app`, con `excludeFiles` para no empaquetar `frontend/`, `tests/`, `supabase/`), más dos rewrites de nivel superior: `/api/(.*)` → servicio `api` y `/(.*)` → servicio `frontend`. El servicio recibe la ruta original (`/api/health`, no `/health`), que coincide con las rutas de `api/index.py`. `frontend/vercel.json` se eliminó (con Root Directory = raíz ya no se usa; con `services` presente, `buildCommand`, `outputDirectory` y `framework` no son válidos en el nivel superior).
  - **Pasos para desplegar (cuando se quiera):** 1) En Vercel: Add New → Project → importar `Otin2/tesis-reabastecimiento`. 2) **Root Directory = raíz del repo** (dejarlo vacío, NO `frontend`). 3) **Framework Preset = Services** (según la guía https://vercel.com/kb/guide/python-backend-on-vercel; el equivalente por CLI es `vercel project update --framework services`). 4) Variables de entorno (Settings → Environment Variables, en Production y Preview): frontend (se leen al construir): `VITE_SUPABASE_URL`, `VITE_SUPABASE_ANON_KEY`; backend: `SUPABASE_URL`, `SUPABASE_SERVICE_ROLE_KEY` y, más adelante, `GEMINI_API_KEY`. La service role **nunca** con prefijo `VITE_`. 5) Deploy; Vercel instala solo `requirements.txt` (producción; `pytest` está en `requirements-dev.txt`).
  - **Por verificar al desplegar:** (a) que el servicio `api` con `root: "."` y entrypoint `api.index:app` funcione: la documentación solo muestra raíces como `backend/` con dependencias dentro de esa carpeta (`pyproject.toml`) y no dice nada de `root: "."` ni de dónde busca `requirements.txt`; si falla, la alternativa es mover `api/` y `requirements.txt` a una carpeta `backend/` (cambiaría los imports `api.*` y los comandos de pruebas, así que se decide aparte); (b) que Vite se detecte como framework del servicio `frontend` y que recargar `/ganancias` no dé 404 (la documentación no muestra un ejemplo de SPA dentro de un servicio); (c) que `/api/health` y `/api/docs` respondan en el dominio de Vercel; (d) que las variables `VITE_*` lleguen al build del frontend; (e) que el nombre exacto del preset "Services" y la ubicación del campo en el panel coincidan con lo escrito aquí.
  - **Plan B si Services no funciona:** desplegar solo el frontend con Root Directory = `frontend` (usa `frontend/vercel.json`, que se conserva) y la API en Render.
- [x] Vercel: documentación consultada el 16-nov-2026. **El límite de 10 s ya no aplica:** con Fluid compute (activo por defecto) el plan Hobby permite hasta 300 s por función (https://vercel.com/docs/functions/limitations), así que el chat con Gemini cabe y mover el backend a Render ya no es necesario por ese motivo. Python soportado: 3.12 (por defecto), 3.13 y 3.14; sin configuración se usa 3.12. Tamaño máximo de una función Python: 500 MB (`frontend/node_modules` no debe entrar: ya está excluido en `vercel.json`).

### 8.3 Motor de reabastecimiento (Python) — `api/motor/`
- **Fase 1 (ya reflejada en la lista de compras del demo):** cantidad = `punto_reorden × 2 − stock`, redondeada hacia arriba a `presentacion_compra`.
- **Fase 2:** consumo diario por insumo (vista `consumo_diario_insumo`) → pronóstico con suavizado exponencial (`statsmodels`, Holt-Winters con estacionalidad semanal si hay datos) frente a **promedio móvil de 4 semanas** → MAPE sobre las últimas 4 semanas → punto de reorden `ROP = d̄·L + SS` con `SS = z·σ_d·√L` (z = 1.65) → cantidad sugerida `max(0, demanda(horizonte = días hasta próxima compra + L) + SS − stock)` → costo estimado.
- "Alcanza X días" en el frontend hoy es simplemente `stock ÷ uso diario promedio`; el motor debe reemplazarlo.
- Determinista, con **tests con casos calculados a mano**.
- [ ] `scripts/generar_ventas_sinteticas.py`: 6 meses de ventas con más ventas en fines de semana, ruido y leve tendencia.

### 8.4 Agente conversacional (Gemini) — `api/agente/`
- SDK `google-genai`, modelo por `GEMINI_MODEL` (por defecto `gemini-2.5-flash`).
- **Flujo de 2 pasos:** (1) llamar a Gemini con `tools`, `automatic_function_calling` desactivado y modo `ANY` para que elija **exactamente una función**; si es `fuera_de_tema`, devolver el texto fijo "Solo puedo ayudarte con el inventario y las ventas del restaurante." sin usar el LLM; (2) el backend ejecuta la función con el `restaurante_id` del token; (3) segunda llamada sin tools para **redactar** con el JSON del resultado. Si algo falla, mensaje amable y nunca una cifra inventada.
- **Funciones de lectura:** `consultar_stock`, `insumos_por_agotarse`, `ventas_por_plato`, `margen_por_plato`, `pedido_sugerido`, `comparar_periodos`, `explicar_compra`, `simular_precio`, `fuera_de_tema`.
- **Funciones de escritura (siempre con confirmación):** registrar venta, compra, merma/uso propio y nota de negocio; agregar un producto a la lista. Guardan primero en `acciones_pendientes` y solo se ejecutan en `/confirmar`.
- `notas_negocio` (eventos, feriados, "no llega el pollo") se inyectan como contexto al motor y al agente.
- Cada interacción a `log_chat`.
- En el demo, `frontend/src/lib/mock.js` (`proponer()` y `chat()`) interpreta frases con reglas simples; sirve de especificación del comportamiento esperado, no de implementación.
- [ ] `scripts/evaluar_agente.py` con banco de **50 consultas** (40 del restaurante, 10 fuera de tema; incluir frases de registro). Mide % de función correcta, % de cifras correctas contra SQL, % de fuera de tema rechazadas y tiempo promedio. Exporta CSV.

### 8.5 Integración y despliegue
- [ ] Conectar el frontend: variables `VITE_SUPABASE_*`, probar login real y ajustar nombres de campos.
- [ ] Probar en un celular real: PDF, compartir, instalar como app, modo claro.
- [ ] Desplegar en Vercel (plan Hobby).
- [x] `.env.example` en la raíz para el backend.

### 8.6 Piloto (4 semanas) y tesis
- [ ] **Línea base antes de empezar:** cómo decide hoy la dueña qué comprar, cuántas veces a la semana se le acaba algo, cuánto se malogra, cuánto tarda en armar la compra.
- [ ] Cargar las recetas y costos reales (importar CSV de insumos, armar platos en Menú y recetas).
- [ ] **Activar la facturación de Gemini** antes del piloto (en el plan gratis Google puede usar los datos para mejorar sus productos).
- [ ] Medir: error del pronóstico frente al baseline, banco de 50 consultas, **tasa de aceptación de recomendaciones** (la lista guarda sugerido vs. ajustado; "Ya compré" registra lo realmente comprado) y cuestionario **TAM** al final (puede ser aparte, p. ej. Google Forms).
- [ ] Consultar con el asesor: si basta un estudio de caso con una usuaria, objetivos específicos exigidos, y consentimiento por escrito para usar los datos.
- [ ] Exportar a CSV la evidencia (`log_chat`, `lista_compras_eventos`).

### 8.7 Opcional / más adelante
- Regla de reposición de insumos de uso general (descuento por plato vendido, o cada N días).
- Modo sin conexión (cola de ventas) y roles con restricciones por pantalla (mozo sin ver ganancias).
- Panel de evidencia para el autor, reportes comparativos más amplios.
- Costos históricos: hoy la ganancia usa el costo **actual** de los insumos, no el del día de la venta.
- Vida útil exacta por lotes si la dueña lo pide.

---

## 9. Mapa del frontend

```
frontend/
├── index.html                  # tema guardado antes de pintar, manifest, íconos
├── vite.config.js              # proxy /api -> localhost:8000
├── public/                     # íconos y manifest de la app instalable
└── src/
    ├── main.jsx · App.jsx      # rutas; Router > Ajustes > Auth
    ├── components/ui.jsx       # Tarjeta, Pill, BotonPrimario, Burbuja, iconos, barra inferior
    ├── components/FormInsumo.jsx   # crear insumo (lo usan Lista e Insumos)
    ├── lib/api.js              # TODAS las llamadas al backend (o al mock en demo) + formatos
    ├── lib/mock.js             # datos y lógica del modo demo (referencia del contrato)
    ├── lib/auth.jsx · supabase.js  # login (demo si no hay variables)
    ├── lib/ajustes.jsx         # tema y preferencias (localStorage)
    ├── lib/lista.js            # texto y PDF de la lista, compartir
    ├── lib/csv.js              # importar insumos desde CSV
    ├── pages/                  # una por pantalla (ver sección 5.1)
    └── styles/tokens.css · app.css   # colores del Figma, claro/oscuro
```

Convenciones: cada pantalla pide datos solo a través de `api.js`; la unidad base se convierte a kg/L solo al mostrar (`fmtCantidad`, `vistaUnidad`); el estado de la lista de compras vive en `localStorage` por día.

---

## 10. Límites conocidos

- El agente del demo es por reglas, no es Gemini.
- Las cifras de ejemplo (ventas, gastos, mermas) están inventadas salvo el lomo saltado, que coincide con el PLAN.
- Si el precio de un insumo sube, los reportes pasados cambian (costo actual, no histórico).
- La vida útil es aproximada: asume que el stock actual viene de la última compra.
- Los datos del modo demo se pierden al recargar.
- Una sola usuaria y 4 semanas dan poca estacionalidad: la tesis es un **estudio de caso**; los datos sintéticos validan el método y los reales muestran que es viable.

---

## 11. Seguridad (el repositorio es público)

- **Nunca subir** `.env`, claves de Supabase (`SERVICE_ROLE`), claves de Gemini ni tokens. `.env` ya está en `.gitignore`; usa `.env.example` sin valores.
- `SUPABASE_SERVICE_ROLE_KEY` y `GEMINI_API_KEY` son **solo del backend**. En el frontend solo va la `anon key`.
- Si una clave se sube por error, **revócala y genera otra** (borrar el commit no basta: el historial es público).
- No subir datos reales de la dueña (ventas, costos, nombres) al repo; cargarlos solo en la base de datos real.
- Cada persona que colabore crea su propio proyecto de Supabase y su propia clave de Gemini para desarrollar.

---

## 12. Trabajar en equipo

- Rama principal: `main`. Para no pisarse, cada uno trabaja en una rama y abre un Pull Request.
- Commits a nombre de cada autor, sin `Co-Authored-By` de Claude.
- Antes de subir: `npm run build` en `frontend/` debe pasar.
- Reparto natural: **uno hace base de datos + API + motor**, otro hace **agente + evaluación**. El contrato de la sección 7 permite avanzar en paralelo sin depender del otro.
