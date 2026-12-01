-- kido: Verfuegbarkeit von Angeboten (Plaetze / ausgebucht)
-- HINWEIS: wurde in Produktion eingespielt, das Feature aber zurueckgenommen (PR #14).
-- Bleibt fuer eine konsistente Migrations-Historie; 20261201150000 macht es rueckgaengig.
-- Werte kommen aus der Quelle (z. B. Freizeitportal: "Plätze", "Freie Plätze", Ausgebucht-Stempel).
-- null = Quelle macht keine Angabe.

alter table public.offers
  add column plaetze_gesamt int check (plaetze_gesamt is null or plaetze_gesamt >= 0),
  add column plaetze_frei   int check (plaetze_frei is null or plaetze_frei >= 0),
  add column ausgebucht     boolean;

comment on column public.offers.ausgebucht is 'true, wenn die Quelle das Angebot als ausgebucht markiert oder keine freien Plaetze mehr hat';

-- Neue Spalten hinten anhaengen (create or replace view erlaubt nur das)
create or replace view public.public_offers
with (security_invoker = true) as
select
  o.id, o.titel, o.kurzbeschreibung, o.kategorie, o.alter_von, o.alter_bis, o.anbieter,
  o.strasse, o.plz, o.ort, o.stadtteil, o.termin_typ, o.start_at, o.end_at, o.ganztaegig,
  o.wochentage, o.uhrzeit_von, o.uhrzeit_bis, o.zeitraum_von, o.zeitraum_bis, o.gueltig_bis,
  o.kosten, o.anmeldung_noetig, o.link_original, o.zuletzt_aktualisiert,
  si.name as quelle_name,
  si.url  as quelle_url,
  o.plaetze_gesamt,
  o.plaetze_frei,
  (o.ausgebucht is true or o.plaetze_frei = 0) as ausgebucht
from public.offers o
cross join lateral private.source_info(o.source_id) si
where si.aktiv
  and (o.gueltig_bis is null or o.gueltig_bis >= current_date);

-- Suche: ausgebuchte Angebote bleiben sichtbar, stehen aber hinten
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
  order by o.ausgebucht, coalesce(o.start_at, o.zeitraum_von::timestamptz) nulls last, o.titel
  limit least(greatest(coalesce(p_limit, 20), 1), 50);
$$;
