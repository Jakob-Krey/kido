-- kido: Testangebote (Todoist-Task 2)
-- Echte Angebote aus der Quelle freizeit.muelheim-ruhr.de, manuell uebernommen am 30.11.2026.
-- Nur Faktenfelder + eigene Kurzbeschreibung, keine Ansprechpersonen (DSGVO).
-- Idempotent (feste UUIDs + ON CONFLICT): lokal per `supabase db reset`,
-- remote per `psql "$DB_URL" -f supabase/seed.sql` bzw. SQL-Editor im Dashboard.
--
-- Konvention wochentage: kleingeschriebene deutsche Namen ('montag' ... 'sonntag').

insert into public.sources (id, name, url, anbieter, anbieter_typ, erlaubnis_status,
                            robots_geprueft, aktiv, notizen)
values (
  '00000000-0000-4000-8000-000000000001',
  'Freizeitportal Stadt Mülheim an der Ruhr',
  'https://freizeit.muelheim-ruhr.de/',
  'Stadt Mülheim an der Ruhr',
  'staedtisch',
  'offen',
  true,
  true,
  'robots.txt geprueft (Crawl-delay 10, /search/ gesperrt). Erlaubnisanfrage an die Stadt steht noch aus.'
)
on conflict (id) do update set
  name = excluded.name, url = excluded.url, anbieter = excluded.anbieter,
  anbieter_typ = excluded.anbieter_typ, robots_geprueft = excluded.robots_geprueft,
  notizen = excluded.notizen;

insert into public.offers (id, source_id, titel, kurzbeschreibung, kategorie, alter_von, alter_bis,
                           anbieter, strasse, plz, stadtteil,
                           termin_typ, start_at, end_at, wochentage, uhrzeit_von, uhrzeit_bis,
                           zeitraum_von, zeitraum_bis, gueltig_bis,
                           kosten, anmeldung_noetig, link_original,
                           plaetze_gesamt, plaetze_frei, ausgebucht)
values
(
  '00000000-0000-4000-8000-000000000101',
  '00000000-0000-4000-8000-000000000001',
  'Tanzworkshop für Kinder',
  'Wöchentlicher, kostenloser Tanzworkshop im Jugendzentrum in Styrum, in Kooperation mit einer Tanzschule. Läuft außerhalb der Schulferien.',
  'sport', 6, 12,
  'Cafe 4 You (Städt. Jugendzentrum)', 'Marktplatz 1', '45476', 'Styrum',
  'regelmaessig',
  '2026-12-01 15:00 Europe/Berlin', '2027-06-01 16:00 Europe/Berlin',
  array['dienstag'], '15:00', '16:00',
  '2026-12-01', '2027-06-01', '2027-06-01',
  'kostenlos', true,
  'https://freizeit.muelheim-ruhr.de/angebote/tanzworkshop_f%C3%BCr_kinder_kooperation_mit_tanzschule_national_vibes',
  12, 12, false
),
(
  '00000000-0000-4000-8000-000000000102',
  '00000000-0000-4000-8000-000000000001',
  'Puppentheaterkurs für 6- bis 8-Jährige',
  'Kostenloser Puppentheaterkurs an vier Montagen im Theater an der Ruhr. Plätze sind begrenzt, Anmeldung über das Freizeitportal.',
  'kreativ', 6, 8,
  'Theater an der Ruhr', 'Akazienallee 61', '45478', 'Speldorf',
  'mehrtaegig',
  '2027-01-11 16:30 Europe/Berlin', '2027-02-01 18:00 Europe/Berlin',
  array['montag'], '16:30', '18:00',
  '2027-01-11', '2027-02-01', '2027-02-01',
  'kostenlos', true,
  'https://freizeit.muelheim-ruhr.de/angebote/puppentheaterkurs_f%C3%BCr_6-_bis_8-j%C3%A4hrige',
  10, 0, true
)
on conflict (id) do update set
  titel = excluded.titel, kurzbeschreibung = excluded.kurzbeschreibung, kategorie = excluded.kategorie,
  alter_von = excluded.alter_von, alter_bis = excluded.alter_bis, anbieter = excluded.anbieter,
  strasse = excluded.strasse, plz = excluded.plz, stadtteil = excluded.stadtteil,
  termin_typ = excluded.termin_typ, start_at = excluded.start_at, end_at = excluded.end_at,
  wochentage = excluded.wochentage, uhrzeit_von = excluded.uhrzeit_von, uhrzeit_bis = excluded.uhrzeit_bis,
  zeitraum_von = excluded.zeitraum_von, zeitraum_bis = excluded.zeitraum_bis,
  gueltig_bis = excluded.gueltig_bis, kosten = excluded.kosten,
  anmeldung_noetig = excluded.anmeldung_noetig, link_original = excluded.link_original,
  plaetze_gesamt = excluded.plaetze_gesamt, plaetze_frei = excluded.plaetze_frei, ausgebucht = excluded.ausgebucht,
  zuletzt_aktualisiert = now();
