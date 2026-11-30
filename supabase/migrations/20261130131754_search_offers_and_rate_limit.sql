-- kido: Backend fuer die Edge Function search-offers
-- 1) public.search_offers: Filter nach Alter und Ort ueber public_offers (RLS gilt fuer den Aufrufer)
-- 2) Rate-Limit: Zaehler pro Schluessel und Zeitfenster (nur Hashes, keine IP-Adressen)
-- 3) Cache fuer KI-Zusammenfassungen pro Alter + Ort
-- Rate-Limit und Cache sind nur fuer service_role (Edge Function) erreichbar.

-- ---------------------------------------------------------------
-- 1) Suche
-- ---------------------------------------------------------------
create or replace function public.search_offers(p_alter int, p_ort text, p_limit int default 20)
returns setof public.public_offers
language sql
stable
security invoker
set search_path = ''
as $$
  select o.*
  from public.public_offers o
  where (o.alter_von is null or o.alter_von <= p_alter)
    and (o.alter_bis is null or o.alter_bis >= p_alter)
    and o.ort = p_ort
  order by coalesce(o.start_at, o.zeitraum_von::timestamptz) nulls last, o.titel
  limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;

revoke execute on function public.search_offers(int, text, int) from public;
grant execute on function public.search_offers(int, text, int) to anon, authenticated, service_role;

-- ---------------------------------------------------------------
-- 2) Rate-Limit
-- ---------------------------------------------------------------
create table private.rate_limits (
  key          text        not null,  -- z. B. 'ip:<sha256>' oder 'global:ai'
  window_start timestamptz not null,
  hits         int         not null default 0,
  primary key (key, window_start)
);

revoke all on private.rate_limits from public, anon, authenticated;

-- Zaehlt einen Treffer; true, solange das Limit im aktuellen Fenster nicht ueberschritten ist.
create or replace function public.hit_rate_limit(p_key text, p_limit int, p_window_seconds int)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_window timestamptz := to_timestamp(floor(extract(epoch from now()) / p_window_seconds) * p_window_seconds);
  v_hits   int;
begin
  insert into private.rate_limits as r (key, window_start, hits)
  values (p_key, v_window, 1)
  on conflict (key, window_start) do update set hits = r.hits + 1
  returning r.hits into v_hits;

  -- gelegentlich alte Fenster aufraeumen
  if random() < 0.02 then
    delete from private.rate_limits where window_start < now() - interval '2 days';
  end if;

  return v_hits <= p_limit;
end;
$$;

revoke execute on function public.hit_rate_limit(text, int, int) from public, anon, authenticated;
grant execute on function public.hit_rate_limit(text, int, int) to service_role;

-- ---------------------------------------------------------------
-- 3) Cache fuer Zusammenfassungen
-- ---------------------------------------------------------------
-- offers_hash: Fingerabdruck der gefundenen Angebote. Aendern sich die Treffer, wird neu zusammengefasst.
create table private.summary_cache (
  alter_jahre int         not null,
  ort         text        not null,
  offers_hash text        not null,
  summary     text        not null,
  created_at  timestamptz not null default now(),
  primary key (alter_jahre, ort)
);

revoke all on private.summary_cache from public, anon, authenticated;

create or replace function public.get_cached_summary(p_alter int, p_ort text, p_offers_hash text, p_max_age_seconds int)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select c.summary
  from private.summary_cache c
  where c.alter_jahre = p_alter
    and c.ort = p_ort
    and c.offers_hash = p_offers_hash
    and c.created_at > now() - make_interval(secs => p_max_age_seconds);
$$;

create or replace function public.put_cached_summary(p_alter int, p_ort text, p_offers_hash text, p_summary text)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into private.summary_cache (alter_jahre, ort, offers_hash, summary, created_at)
  values (p_alter, p_ort, p_offers_hash, p_summary, now())
  on conflict (alter_jahre, ort) do update
    set offers_hash = excluded.offers_hash, summary = excluded.summary, created_at = excluded.created_at;
$$;

revoke execute on function public.get_cached_summary(int, text, text, int) from public, anon, authenticated;
revoke execute on function public.put_cached_summary(int, text, text, text) from public, anon, authenticated;
grant execute on function public.get_cached_summary(int, text, text, int) to service_role;
grant execute on function public.put_cached_summary(int, text, text, text) to service_role;
