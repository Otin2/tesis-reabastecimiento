-- =====================================================================
-- refrescar_demo.sql — deja la cuenta DEMO "como recién cargada"
--
-- seed_demo.sql carga la demo con fechas relativas al día de la carga: 26 semanas de ventas (una venta
-- de cierre por día, lunes a sábado) que terminan ese día, compras de carnes de ayer y anteayer, etc.
-- Con los días, "Ventas de hoy" sale en 0, las ventas quedan fuera de "esta semana", las carnes salen
-- vencidas y el menú planificado se queda sin días futuros. Este script mueve hacia adelante las fechas
-- del restaurante 'Restaurante Demo' (y SOLO de ese).
--
-- Se puede ejecutar cualquier día y las veces que se quiera (idempotente): después de correrlo la
-- última venta es del último día operativo, así que una segunda corrida calcula 0 días y no mueve nada
-- (solo completa el menú planificado de los próximos días si faltara).
-- No tiene begin/commit: el bloque DO ya es una sola transacción (todo o nada), y así se puede
-- ensayar dentro de una transacción propia que luego se deshace.
--
-- Qué NO cambia
--  * El stock: no se insertan ni se borran movimientos ni ventas; solo se cambian fechas.
--    Los triggers que tocan el stock son "after insert" y no se disparan con un update.
--    El resumen incluye una huella del stock antes y después para comprobarlo.
--  * ventas.estado no se toca (el trigger venta_anula es "after update of estado": no se dispara).
--  * check_tenant ("before insert or update") sí se dispara en compras, movimientos_inventario y
--    menu_planificado, pero pasa siempre: las filas siguen siendo del mismo restaurante.
--  * compra_vence es "before insert": no recalcula vence_el en un update, por eso se mueve aquí.
--
-- Día de referencia
--   objetivo = último día operativo hasta hoy (hora de Lima): hoy, o el sábado si hoy es domingo
--   (los domingos no se vende). d = objetivo − día de la última venta (0 si ya está al día).
--   DECISIÓN: se usa "objetivo" y no "hoy" para que el script sea idempotente un domingo. Con "hoy",
--   un domingo daría d = 1 en cada corrida (la última venta nunca puede ser domingo) y movería todo un
--   día más cada vez que se ejecute. Costo: si la demo se carga un domingo, sus compras quedan con
--   "ayer" y "anteayer" contados desde el domingo, pero el refresco las trata como del sábado (un día
--   de diferencia; las carnes siguen "por vencer").
--
-- Qué se mueve
--  * ventas.fecha y menu_planificado.fecha: S = 7 × techo(d / 7) días y, lo que quede después de hoy,
--    182 días hacia atrás (DECISIÓN 1).
--  * movimientos_inventario de tipo 'venta': toman la fecha de su venta (el seed los deja así; el
--    libro de movimientos cuenta la misma historia que las ventas).
--  * El resto, + d días exactos: compras.fecha y vence_el, los demás movimientos (compras, mermas,
--    ajustes, anulaciones), notas_negocio (vigente_desde, vigente_hasta, created_at),
--    acciones_pendientes (created_at, resuelta_at), log_chat.created_at, lista_compras_eventos.created_at
--    y los gastos puntuales. Así "el pollo vence mañana", la nota del cumpleaños vigente esta semana,
--    etc., quedan igual que el día de la carga. ventas.anulada_at: + d, sin quedar antes de la venta
--    ni después de ahora.
--  * Gastos fijos: ver DECISIÓN 2.
--  * Menú planificado de los próximos 14 días: se completa al final (DECISIÓN 3).
--
-- DECISIÓN 1 — Historial circular de 26 semanas (ventas y menú planificado)
--   El seed tiene 26 semanas completas (lunes a sábado; ciclo = 182 días = 26 × 7) y la venta de
--   cada día depende del día de la semana (el viernes y el sábado se vende más). Si las ventas se
--   movieran d días con d no múltiplo de 7, los picos caerían en otros días y el motor de pronóstico
--   aprendería una estacionalidad semanal falsa; además habría ventas en domingo. Por eso se mueven
--   S = 7 × techo(d / 7) días (semanas completas, S >= d) y las que quedan en el futuro (fecha de Lima
--   > hoy) se "reciclan" 182 días hacia atrás: van al borde más antiguo del historial, en el mismo día
--   de la semana. Ninguna venta se crea ni se borra.
--   (El refresco anterior usaba 56 días porque el seed anterior tenía 8 semanas; ahora son 182.)
--
--   Prueba (L = día de la última venta antes de correr, T = objetivo, d = T − L, S = d + e, 0 <= e <= 6):
--    * El historial cubre [L − 181, L] (26 semanas: los domingos sin ventas).
--    * El contenido del día x pasa a x + S. Queda en el futuro si x + S > T (que equivale a > hoy:
--      un domingo no tiene ventas), o sea x > L − e: son los últimos e días del historial, que
--      después de restar 182 quedan en (T − 182, T + e − 182].
--    * Lo no reciclado ocupa [T + e − 181, T]: empieza justo donde termina lo reciclado. Como el ciclo
--      es de semanas completas no hay huecos ni días repetidos (el refresco anterior, con 57 días en
--      un ciclo de 56, dejaba un día doble; este no).
--    * T recibe el contenido de L − e (mismo día de la semana). La última venta queda en T, así que
--      una segunda corrida calcula d = 0 y no hace nada.
--    * Ejemplo: L = sáb 28-nov, T = mié 2-dic → d = 4, S = 7, e = 3. Las ventas del jue 26 al sáb
--      28-nov pasarían al 3–5-dic (futuro) y se reciclan al 4–6-jun; el mié 2-dic recibe el contenido
--      del mié 25-nov.
--   Menú planificado: se mueve igual que las ventas para que el plan de cada día siga coincidiendo con
--   lo que se vendió ese día. No se puede hacer con un update fila por fila: (restaurante, fecha,
--   plato) es único y un plato que se repite cada semana chocaría con la fila que todavía no se movió.
--   Por eso se calculan las fechas nuevas en una tabla temporal, se borra y se vuelve a insertar.
--   El plan futuro (después de la última venta) se borra antes y se regenera (DECISIÓN 3): si alguien
--   lo editó en la demo, esos cambios se pierden.
--
-- DECISIÓN 2 — Gastos
--   * Fijos (gasto_fijo_id no nulo): son por mes calendario. No se mueven; se llama a
--     generar_gastos_mes para el mes actual y los dos anteriores (como el seed). No duplica:
--     si ya existen no hace nada. Moverlos chocaría con el índice único (gasto_fijo_id, periodo).
--     Los meses más antiguos se conservan (no se borra nada; ver la línea comentada abajo).
--   * Puntuales (gasto_fijo_id nulo): el seed no crea ninguno, pero quien usa la demo puede
--     agregarlos desde la app. Se mueven + d días como el resto de los hechos del negocio.
--     periodo es una columna generada: se recalcula sola.
--
-- DECISIÓN 3 — Menú de los próximos 14 días
--   El motor necesita el menú futuro. Para cada día operativo f entre mañana y hoy + 14 que no tenga
--   plan, se copia el plan del día f − 182, que existe gracias al historial circular. Se hace aunque
--   d = 0 (no duplica: solo llena días vacíos).
--
-- Fecha de referencia: la última venta de cualquier tipo. Si alguien registra una venta en la demo
-- después de la carga, esa venta pasa a ser la referencia; si fue hoy, d = 0 y no se mueve nada.
-- =====================================================================

do $$
declare
  v_rest uuid;
  v_n_rest int;
  v_ciclo constant int := 182;                     -- 26 semanas: debe coincidir con seed_demo.sql
  v_hoy date := (now() at time zone 'America/Lima')::date;
  v_objetivo date;                                 -- último día operativo hasta hoy
  v_ultima date;
  v_d int := 0;              -- días a mover (todo menos ventas y menú planificado)
  v_s int := 0;              -- días a mover las ventas y el menú (múltiplo de 7)
  v_stock_antes text; v_stock_despues text;
  n_ventas int := 0; n_recicladas int := 0; n_anuladas int := 0; n_compras int := 0; n_movs_venta int := 0;
  n_movs int := 0; n_notas int := 0; n_acciones int := 0; n_log int := 0; n_eventos int := 0;
  n_puntuales int := 0; n_fijos int := 0; n_plan_borrado_futuro int := 0; n_plan int := 0; n_plan_nuevo int := 0;
  v_resumen jsonb;
begin
  perform set_config('search_path', '', true);

  select count(*), min(id::text)::uuid into v_n_rest, v_rest
    from public.restaurantes where nombre = 'Restaurante Demo';
  if v_n_rest = 0 then
    raise exception 'No existe el "Restaurante Demo". Cargarlo primero con seed_demo.sql.';
  elsif v_n_rest > 1 then
    raise exception 'Hay % restaurantes llamados "Restaurante Demo". Dejar uno solo antes de refrescar.', v_n_rest;
  end if;

  v_objetivo := v_hoy - case when extract(isodow from v_hoy) = 7 then 1 else 0 end;
  select max((fecha at time zone 'America/Lima')::date) into v_ultima
    from public.ventas where restaurante_id = v_rest;
  v_d := greatest(coalesce(v_objetivo - v_ultima, 0), 0);
  v_s := ((v_d + 6) / 7) * 7;

  select md5(coalesce(string_agg(format('%s:%s', id, stock), ',' order by id), ''))
    into v_stock_antes from public.insumos where restaurante_id = v_rest;

  if v_d > 0 then
    -- Ventas: semanas completas y reciclado de lo que quede en el futuro (DECISIÓN 1).
    update public.ventas set fecha = fecha + make_interval(days => v_s)
     where restaurante_id = v_rest;
    get diagnostics n_ventas = row_count;

    update public.ventas set fecha = fecha - make_interval(days => v_ciclo)
     where restaurante_id = v_rest and (fecha at time zone 'America/Lima')::date > v_hoy;
    get diagnostics n_recicladas = row_count;

    update public.ventas
       set anulada_at = greatest(fecha, least(now(), anulada_at + make_interval(days => v_d)))
     where restaurante_id = v_rest and anulada_at is not null;
    get diagnostics n_anuladas = row_count;

    -- Menú planificado: el plan futuro se regenera al final; el historial se mueve como las ventas.
    delete from public.menu_planificado where restaurante_id = v_rest and fecha > v_ultima;
    get diagnostics n_plan_borrado_futuro = row_count;

    drop table if exists pg_temp._plan_movido;
    create temp table _plan_movido on commit drop as
    select plato_id,
           case when fecha + v_s > v_hoy then fecha + v_s - v_ciclo else fecha + v_s end as fecha
      from public.menu_planificado
     where restaurante_id = v_rest;

    delete from public.menu_planificado where restaurante_id = v_rest;
    insert into public.menu_planificado (restaurante_id, fecha, plato_id)
    select v_rest, fecha, plato_id from pg_temp._plan_movido;
    get diagnostics n_plan = row_count;

    -- Movimientos de venta: la fecha de su venta. El resto: + d días exactos.
    update public.movimientos_inventario m set fecha = v.fecha
      from public.ventas v
     where m.venta_id = v.id and m.tipo = 'venta' and m.restaurante_id = v_rest;
    get diagnostics n_movs_venta = row_count;

    update public.movimientos_inventario set fecha = fecha + make_interval(days => v_d)
     where restaurante_id = v_rest and not (tipo = 'venta' and venta_id is not null);
    get diagnostics n_movs = row_count;

    update public.compras
       set fecha = fecha + make_interval(days => v_d), vence_el = vence_el + v_d
     where restaurante_id = v_rest;
    get diagnostics n_compras = row_count;

    update public.notas_negocio
       set vigente_desde = vigente_desde + v_d, vigente_hasta = vigente_hasta + v_d,
           created_at = created_at + make_interval(days => v_d)
     where restaurante_id = v_rest;
    get diagnostics n_notas = row_count;

    update public.acciones_pendientes
       set created_at = created_at + make_interval(days => v_d),
           resuelta_at = resuelta_at + make_interval(days => v_d)
     where restaurante_id = v_rest;
    get diagnostics n_acciones = row_count;

    update public.log_chat set created_at = created_at + make_interval(days => v_d)
     where restaurante_id = v_rest;
    get diagnostics n_log = row_count;

    update public.lista_compras_eventos set created_at = created_at + make_interval(days => v_d)
     where restaurante_id = v_rest;
    get diagnostics n_eventos = row_count;

    -- Gastos puntuales: + d días (DECISIÓN 2).
    update public.gastos set fecha = fecha + v_d
     where restaurante_id = v_rest and gasto_fijo_id is null;
    get diagnostics n_puntuales = row_count;
  end if;

  -- Menú de los próximos 14 días: copia el día f − 182 en los días operativos que no tengan plan
  -- (DECISIÓN 3; se corre aunque d = 0).
  insert into public.menu_planificado (restaurante_id, fecha, plato_id)
  select v_rest, f.dia, m.plato_id
  from (select v_hoy + k as dia from generate_series(1, 14) k) f
  join public.menu_planificado m on m.restaurante_id = v_rest and m.fecha = f.dia - v_ciclo
  where extract(isodow from f.dia) <= 6
    and not exists (select 1 from public.menu_planificado x where x.restaurante_id = v_rest and x.fecha = f.dia);
  get diagnostics n_plan_nuevo = row_count;

  -- Gastos fijos del mes actual y los dos anteriores (no duplica; se corre aunque d = 0).
  n_fijos := public.generar_gastos_mes(v_rest, v_hoy)
           + public.generar_gastos_mes(v_rest, (v_hoy - interval '1 month')::date)
           + public.generar_gastos_mes(v_rest, (v_hoy - interval '2 months')::date);
  -- Opcional (no se hace): borrar los gastos fijos de meses más antiguos que el historial de ventas.
  -- delete from public.gastos where restaurante_id = v_rest and gasto_fijo_id is not null
  --    and periodo < date_trunc('month', v_hoy - interval '2 months')::date;

  select md5(coalesce(string_agg(format('%s:%s', id, stock), ',' order by id), ''))
    into v_stock_despues from public.insumos where restaurante_id = v_rest;
  if v_stock_antes is distinct from v_stock_despues then
    raise exception 'El stock cambió al refrescar la demo: no se guarda nada.';
  end if;

  v_resumen := jsonb_build_object(
    'hoy', v_hoy,
    'ultimo_dia_operativo', v_objetivo,
    'ultima_venta_antes', v_ultima,
    'ultima_venta_despues', (select max((fecha at time zone 'America/Lima')::date) from public.ventas where restaurante_id = v_rest),
    'primera_venta_despues', (select min((fecha at time zone 'America/Lima')::date) from public.ventas where restaurante_id = v_rest),
    'dias_desplazados', v_d,
    'dias_desplazadas_ventas_y_menu', v_s,
    'ventas_movidas', n_ventas,
    'ventas_recicladas_182_dias_atras', n_recicladas,
    'ventas_anuladas_ajustadas', n_anuladas,
    'menu_planificado_movido', n_plan,
    'menu_planificado_futuro_borrado', n_plan_borrado_futuro,
    'menu_planificado_futuro_agregado', n_plan_nuevo,
    'dias_con_menu_futuro', (select count(distinct fecha) from public.menu_planificado
                               where restaurante_id = v_rest and fecha > v_hoy),
    'movimientos_de_venta', n_movs_venta,
    'otros_movimientos', n_movs,
    'compras', n_compras,
    'notas_negocio', n_notas,
    'acciones_pendientes', n_acciones,
    'log_chat', n_log,
    'lista_compras_eventos', n_eventos,
    'gastos_puntuales', n_puntuales,
    'gastos_fijos_generados', n_fijos,
    'stock_sin_cambios', v_stock_antes = v_stock_despues,
    'ventas_de_hoy', (select count(*) from public.ventas where restaurante_id = v_rest
                        and (fecha at time zone 'America/Lima')::date = v_hoy));
  if v_d = 0 then
    v_resumen := v_resumen || jsonb_build_object('nota', 'La demo ya estaba al día: no se movió ninguna fecha.');
  end if;

  raise notice 'Refrescar demo: %', v_resumen;
  perform set_config('demo.resumen_refresco', v_resumen::text, false);
end $$;

-- Resumen de lo que hizo (también sale como NOTICE).
select jsonb_pretty(current_setting('demo.resumen_refresco', true)::jsonb) as resumen;
