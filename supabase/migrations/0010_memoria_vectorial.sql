-- =====================================================================
-- 0010_memoria_vectorial.sql
--
-- Memoria del negocio: arquitectura híbrida relacional + vectorial en la misma base (pgvector).
--  1) extensión vector   en el schema extensions (no en public, como pide Supabase).
--  2) documentos         textos vectorizados por restaurante: las notas del negocio y una ficha por
--                        insumo y por plato. Es un índice DERIVADO: se puede borrar y regenerar desde
--                        las tablas de siempre (el backend lo hace con /api/memoria/reindexar).
--                        Solo lectura para los usuarios; escribe el backend con la service role.
--  3) buscar_documentos  búsqueda por palabras (texto completo), vectorial (coseno) o híbrida
--                        (Reciprocal Rank Fusion de las dos). Siempre filtrada por el restaurante.
--
-- Los embeddings los calcula el backend (Gemini, 768 dimensiones, normalizados) y llegan ya hechos:
-- la base no llama a ningún servicio externo.
-- =====================================================================

create extension if not exists vector with schema extensions;

-- ---------- 1) Documentos ----------
create table public.documentos (
  id bigint generated always as identity primary key,
  restaurante_id uuid not null references public.restaurantes on delete cascade,
  tipo text not null check (tipo in ('nota', 'insumo', 'plato')),
  ref_id bigint,                              -- id de la nota, insumo o plato de origen
  titulo text,
  texto text not null,
  embedding extensions.vector(768),           -- null mientras no se vectorice (la búsqueda por palabras igual lo encuentra)
  tsv tsvector generated always as
    (to_tsvector('spanish'::regconfig, coalesce(titulo, '') || ' ' || texto)) stored,
  creado_at timestamptz not null default now(),
  unique (restaurante_id, tipo, ref_id)       -- permite el upsert al reindexar
);

-- HNSW con distancia coseno: los vectores vienen normalizados, así que coseno = producto punto.
create index on public.documentos using hnsw (embedding extensions.vector_cosine_ops);
create index on public.documentos using gin (tsv);
create index on public.documentos (restaurante_id);

alter table public.documentos enable row level security;
create policy "leer lo propio" on public.documentos for select to authenticated
  using (restaurante_id = (select private.mi_restaurante()));

-- ---------- 2) Búsqueda ----------
-- p_modo: 'palabras' | 'vectorial' | 'hibrida'. p_embedding puede ser null en 'palabras'.
-- Puntaje: palabras = ts_rank_cd; vectorial = similitud coseno (1 − distancia);
-- hibrida = Σ 1/(60 + puesto) sobre los 20 primeros de cada lista (RRF, k = 60).
-- Es SQL (no plpgsql) para que los nombres de salida no choquen con las columnas de la tabla.
create or replace function public.buscar_documentos(
  p_restaurante uuid, p_texto text, p_embedding extensions.vector(768), p_modo text, p_k int default 5)
returns table (id bigint, tipo text, ref_id bigint, titulo text, texto text, puntaje double precision, creado_at timestamptz)
language sql stable security definer set search_path = '' as $fn$
  with
  consulta as (select websearch_to_tsquery('spanish'::regconfig, coalesce(p_texto, '')) as q),
  pal as (
    select d.id, ts_rank_cd(d.tsv, c.q)::float8 as s,
           row_number() over (order by ts_rank_cd(d.tsv, c.q) desc, d.id) as rk
    from public.documentos d, consulta c
    where d.restaurante_id = p_restaurante and p_modo in ('palabras', 'hibrida') and d.tsv @@ c.q
    order by s desc, d.id
    limit 20
  ),
  -- Primero los 20 más cercanos (así puede usar el índice HNSW) y recién después se numeran.
  cerca as (
    select d.id, (d.embedding operator(extensions.<=>) p_embedding)::float8 as dist
    from public.documentos d
    where d.restaurante_id = p_restaurante and p_modo in ('vectorial', 'hibrida')
      and p_embedding is not null and d.embedding is not null
    order by d.embedding operator(extensions.<=>) p_embedding
    limit 20
  ),
  vec as (select v.id, 1 - v.dist as s, row_number() over (order by v.dist, v.id) as rk from cerca v),
  fusion as (
    select coalesce(p.id, v.id) as id,
           case p_modo
             when 'palabras' then p.s
             when 'vectorial' then v.s
             else coalesce(1.0 / (60 + p.rk), 0)::float8 + coalesce(1.0 / (60 + v.rk), 0)::float8
           end as puntaje
    from pal p full join vec v on v.id = p.id
  )
  select d.id, d.tipo, d.ref_id, d.titulo, d.texto, f.puntaje, d.creado_at
  from fusion f join public.documentos d on d.id = f.id
  where f.puntaje is not null
  order by f.puntaje desc, d.id
  limit least(greatest(coalesce(p_k, 5), 1), 20)
$fn$;

-- Recibe p_restaurante como parámetro: solo el backend (service role) puede llamarla.
revoke execute on function public.buscar_documentos(uuid, text, extensions.vector, text, int) from public, anon, authenticated;
grant execute on function public.buscar_documentos(uuid, text, extensions.vector, text, int) to service_role;
