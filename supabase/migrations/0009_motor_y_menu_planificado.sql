-- =====================================================================
-- 0009_motor_y_menu_planificado.sql
-- PENDIENTE DE APLICAR en "Tesis_Reabastecimiento".
--
-- Base para el motor de reabastecimiento y el menú planificado:
--  1) platos.categoria     admite también 'Entrada' y 'Segundo' (el menú del día lleva 1 de cada una).
--  2) insumos              dos parámetros del motor: cada_dias (cada cuántos días operativos se compra)
--                          y z (nivel de servicio; 1.65 ≈ 95 %).
--  3) menu_planificado     qué platos se ofrecen cada día (lunes a sábado). Solo lectura para los
--                          usuarios; se escribe con guardar_menu_dia (solo el backend).
--  4) trg_check_tenant     rama nueva: el plato planificado debe ser del mismo restaurante.
--  5) guardar_menu_dia     reemplaza el menú planificado de un día.
-- =====================================================================

-- ---------- 1) Categorías de plato ----------
-- Es el nombre por defecto del check de columna creado en 0001.
alter table public.platos drop constraint if exists platos_categoria_check;
alter table public.platos add constraint platos_categoria_check
  check (categoria in ('Menú', 'Carta', 'Bebidas', 'Entrada', 'Segundo'));

-- ---------- 2) Parámetros del motor por insumo ----------
alter table public.insumos
  add column cada_dias int not null default 6 check (cada_dias > 0),
  add column z numeric not null default 1.65 check (z >= 0);

-- ---------- 3) Menú planificado ----------
create table public.menu_planificado (
  id bigint generated always as identity primary key,
  restaurante_id uuid not null references public.restaurantes on delete cascade,
  fecha date not null,
  plato_id bigint not null references public.platos on delete cascade,
  unique (restaurante_id, fecha, plato_id)
);
create index on public.menu_planificado (plato_id);

alter table public.menu_planificado enable row level security;
create policy "leer lo propio" on public.menu_planificado for select to authenticated
  using (restaurante_id = (select private.mi_restaurante()));

-- ---------- 4) Integridad entre restaurantes (se conservan las ramas anteriores) ----------
create or replace function public.trg_check_tenant() returns trigger
language plpgsql set search_path = '' as $$
declare ok boolean := true;
begin
  if tg_table_name = 'recetas' then
    ok := (select restaurante_id from public.platos where id = new.plato_id)
        = (select restaurante_id from public.insumos where id = new.insumo_id);
  elsif tg_table_name = 'venta_detalle' then
    ok := (select restaurante_id from public.ventas where id = new.venta_id)
        = (select restaurante_id from public.platos where id = new.plato_id);
  elsif tg_table_name in ('compras', 'movimientos_inventario') then
    ok := (select restaurante_id from public.insumos where id = new.insumo_id) = new.restaurante_id;
  elsif tg_table_name = 'menu_planificado' then
    ok := (select restaurante_id from public.platos where id = new.plato_id) = new.restaurante_id;
  end if;
  if not coalesce(ok, false) then
    raise exception 'Los datos pertenecen a restaurantes distintos (%)', tg_table_name;
  end if;
  return new;
end $$;

create trigger check_tenant before insert or update on public.menu_planificado
  for each row execute function public.trg_check_tenant();

-- ---------- 5) Guardar el menú de un día ----------
-- p_platos: ids de los platos de ese día (puede venir vacío para dejar el día sin plan).
create or replace function public.guardar_menu_dia(p_restaurante uuid, p_fecha date, p_platos bigint[])
returns jsonb language plpgsql set search_path = '' as $$
declare v_ids bigint[]; v_n int;
begin
  if p_fecha is null then raise exception 'Falta la fecha'; end if;
  if extract(isodow from p_fecha) = 7 then
    raise exception 'El restaurante no atiende los domingos';
  end if;
  -- Sin repetidos; un arreglo nulo equivale a ningún plato.
  select coalesce(array_agg(distinct x), '{}') into v_ids from unnest(coalesce(p_platos, '{}')) as x;

  if exists (
    select 1 from unnest(v_ids) as x
    left join public.platos p on p.id = x and p.restaurante_id = p_restaurante
    where p.id is null
  ) then
    raise exception 'Hay platos que no existen';
  end if;
  if exists (select 1 from public.platos where id = any (v_ids) and not activo) then
    raise exception 'Hay platos desactivados';
  end if;

  delete from public.menu_planificado where restaurante_id = p_restaurante and fecha = p_fecha;
  insert into public.menu_planificado (restaurante_id, fecha, plato_id)
  select p_restaurante, p_fecha, x from unnest(v_ids) as x;
  v_n := coalesce(array_length(v_ids, 1), 0);
  return jsonb_build_object('ok', true, 'fecha', p_fecha, 'platos', v_n);
end $$;

revoke execute on function public.guardar_menu_dia(uuid, date, bigint[]) from public, anon, authenticated;
