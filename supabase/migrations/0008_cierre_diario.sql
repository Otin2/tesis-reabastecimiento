-- =====================================================================
-- 0008_cierre_diario.sql
-- PENDIENTE DE APLICAR en "Tesis_Reabastecimiento".
--
-- Cierre diario de ventas: la dueña registra al final del día cuántos platos vendió de cada uno,
-- sin forma de pago ni mesa. En la base no cambia nada de las ventas (metodo_pago y tipo ya tienen
-- valores por defecto: 'efectivo' y 'mesa').
--
-- Lo único que cambia: confirmar_accion devuelve también `venta_id` cuando confirma una venta,
-- para que el Asistente pueda ofrecer "Deshacer" (anular esa venta) igual que la pantalla Vender.
-- =====================================================================

create or replace function public.confirmar_accion(p_restaurante uuid, p_usuario uuid, p_accion uuid)
returns jsonb language plpgsql set search_path = '' as $$
declare a record; r jsonb; msg text; v_venta bigint;
begin
  select * into a from public.acciones_pendientes
   where id = p_accion and restaurante_id = p_restaurante and user_id = p_usuario for update;
  if not found then raise exception 'La acción no existe'; end if;
  if a.estado <> 'pendiente' then raise exception 'La acción ya está %', a.estado; end if;

  if a.tipo = 'venta' then
    r := public.registrar_venta(p_restaurante, p_usuario, a.payload -> 'items',
           coalesce(a.payload ->> 'metodo_pago', 'efectivo'), coalesce(a.payload ->> 'tipo', 'mesa'), a.payload ->> 'mesa');
    v_venta := (r ->> 'id')::bigint;
    msg := 'Ventas registradas. Total S/ ' || to_char((r ->> 'total')::numeric, 'FM999990.00');
  elsif a.tipo = 'compra' then
    perform public.registrar_compra(p_restaurante, p_usuario, a.payload -> 'lineas');
    msg := 'Compra registrada. El stock y el costo se actualizaron.';
  elsif a.tipo in ('merma', 'consumo_propio') then
    perform public.ajustar_stock(p_restaurante, p_usuario, (a.payload ->> 'insumo_id')::bigint, a.tipo,
              (a.payload ->> 'cantidad')::numeric, a.payload ->> 'motivo');
    msg := 'Anotado. El stock bajó.';
  elsif a.tipo = 'nota' then
    insert into public.notas_negocio (restaurante_id, texto, origen, creado_por)
    values (p_restaurante, a.payload ->> 'texto', 'chat', p_usuario);
    msg := 'Anotado. Lo tendré en cuenta en las recomendaciones.';
  else
    raise exception 'Este tipo de acción no se guarda en la base';
  end if;

  update public.acciones_pendientes set estado = 'confirmada', resuelta_at = now() where id = p_accion;
  -- venta_id solo aparece cuando se confirmó una venta.
  return jsonb_strip_nulls(jsonb_build_object('ok', true, 'mensaje', msg, 'venta_id', v_venta));
end $$;

revoke execute on function public.confirmar_accion(uuid, uuid, uuid) from public, anon, authenticated;
