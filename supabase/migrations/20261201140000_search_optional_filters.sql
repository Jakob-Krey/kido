-- kido: Alter und Ort sind bei der Suche optional (null = kein Filter)
create or replace function public.search_offers(p_alter int, p_ort text, p_limit int default 20)
returns setof public.public_offers
language sql
stable
security invoker
set search_path = ''
as $$
  select o.*
  from public.public_offers o
  where (p_alter is null or o.alter_von is null or o.alter_von <= p_alter)
    and (p_alter is null or o.alter_bis is null or o.alter_bis >= p_alter)
    and (p_ort is null or o.ort = p_ort)
  order by coalesce(o.start_at, o.zeitraum_von::timestamptz) nulls last, o.titel
  limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;
