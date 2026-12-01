-- kido: Verfuegbarkeits-Spalten wieder entfernen (Feature zurueckgenommen, siehe Todoist-Idee)
-- View und Suche haengen am Zeilentyp der View -> beide neu anlegen.

drop function if exists public.search_offers(int, text, int);
drop view if exists public.public_offers;

alter table public.offers
  drop column if exists plaetze_gesamt,
  drop column if exists plaetze_frei,
  drop column if exists ausgebucht;

create view public.public_offers
with (security_invoker = true) as
select
  o.id, o.titel, o.kurzbeschreibung, o.kategorie, o.alter_von, o.alter_bis, o.anbieter,
  o.strasse, o.plz, o.ort, o.stadtteil, o.termin_typ, o.start_at, o.end_at, o.ganztaegig,
  o.wochentage, o.uhrzeit_von, o.uhrzeit_bis, o.zeitraum_von, o.zeitraum_bis, o.gueltig_bis,
  o.kosten, o.anmeldung_noetig, o.link_original, o.zuletzt_aktualisiert,
  si.name as quelle_name,
  si.url  as quelle_url
from public.offers o
cross join lateral private.source_info(o.source_id) si
where si.aktiv
  and (o.gueltig_bis is null or o.gueltig_bis >= current_date);

revoke all on public.public_offers from anon, authenticated;
grant select on public.public_offers to anon, authenticated;
grant select on public.public_offers to service_role;

-- Suche mit optionalem Alter und Ort (wie 20261201140000)
create function public.search_offers(p_alter int, p_ort text, p_limit int default 20)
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

revoke execute on function public.search_offers(int, text, int) from public;
grant execute on function public.search_offers(int, text, int) to anon, authenticated, service_role;
