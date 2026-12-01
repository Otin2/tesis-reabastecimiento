-- =====================================================================
-- 0011_palabras_parcial.sql
--
-- La búsqueda por palabras de buscar_documentos exigía TODAS las palabras de la pregunta (AND), así
-- que "¿qué me dijo el pollero?" no encontraba nada si una nota no decía "dijo". Eso dejaba a la
-- búsqueda por palabras peor de lo que es en la práctica y la comparación con la vectorial no era
-- justa. Ahora basta con alguna palabra (OR) y el ranking (ts_rank_cd) premia a la que tiene más.
-- La híbrida usa la misma lista, así que también mejora. Solo cambia la función; tabla e índices igual.
-- =====================================================================

create or replace function public.buscar_documentos(
  p_restaurante uuid, p_texto text, p_embedding extensions.vector(768), p_modo text, p_k int default 5)
returns table (id bigint, tipo text, ref_id bigint, titulo text, texto text, puntaje double precision, creado_at timestamptz)
language sql stable security definer set search_path = '' as $fn$
  with
  -- Coincidencia PARCIAL: websearch_to_tsquery une las palabras con AND (&); aquí se cambian por OR (|)
  -- para que baste con que el documento tenga alguna. ts_rank_cd sigue premiando al que tiene más.
  -- Se castea a tsquery (sin volver a normalizar) porque las palabras ya vienen en su raíz.
  consulta as (
    -- Un "-palabra" (exclusión) conserva su & para no volverse "o cualquier cosa sin esa palabra".
    select regexp_replace(websearch_to_tsquery('spanish'::regconfig, coalesce(p_texto, ''))::text,
                          ' & (?!!)', ' | ', 'g')::tsquery as q
  ),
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
