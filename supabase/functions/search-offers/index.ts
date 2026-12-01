// Supabase Edge Function: Alter + Ort -> passende Angebote + kurze KI-Zusammenfassung.
// Antwort: { summary: string, offers: Offer[] }
//
// Umgebungsvariablen:
//   SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY  (setzt Supabase automatisch)
//   ANTHROPIC_API_KEY  optional; ohne Key gibt es eine einfache Zusammenfassung ohne KI
//   ALLOWED_ORIGINS    optional, kommagetrennt; Standard: GitHub-Pages-Vorschau + lokaler Astro-Server
import Anthropic from "@anthropic-ai/sdk";
import { createClient } from "@supabase/supabase-js";
import { aiSummary, fallbackSummary, matchesKosten, type Offer, offersHash, parseInput, sha256 } from "./core.ts";

const IP_LIMIT = 20; // Anfragen pro IP ...
const IP_WINDOW_S = 600; // ... in 10 Minuten
const AI_DAILY_LIMIT = 500; // KI-Aufrufe pro Tag insgesamt (zusaetzlich zum Limit in der Anthropic Console)
const CACHE_MAX_AGE_S = 24 * 60 * 60; // Zusammenfassung pro Alter + Ort ca. 1 Tag cachen
const MAX_OFFERS = 20;
const MAX_OFFERS_BEFORE_FILTER = 200; // mit Kostenfilter mehr laden, dann filtern (kosten ist Freitext)

const allowedOrigins = (Deno.env.get("ALLOWED_ORIGINS") ?? "https://jakob-krey.github.io,http://localhost:4321")
  .split(",").map((s) => s.trim()).filter(Boolean);

const env = (name: string) => {
  const v = Deno.env.get(name);
  if (!v) throw new Error(`${name} fehlt`);
  return v;
};

// anon: Suche laeuft mit denselben Rechten wie ein Besucher (RLS greift).
const db = createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), { auth: { persistSession: false } });
// service_role: nur fuer Rate-Limit und Cache, verlaesst nie den Server.
const admin = createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), { auth: { persistSession: false } });

const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
const anthropic = apiKey ? new Anthropic({ apiKey, timeout: 15_000, maxRetries: 1 }) : null;

function corsHeaders(origin: string | null): HeadersInit {
  const headers: Record<string, string> = {
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
    "Vary": "Origin",
  };
  if (origin && allowedOrigins.includes(origin)) headers["Access-Control-Allow-Origin"] = origin;
  return headers;
}

function json(body: unknown, status: number, origin: string | null) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders(origin), "Content-Type": "application/json; charset=utf-8" },
  });
}

/** Zaehlt einen Treffer. Bei DB-Fehlern wird nicht blockiert (Seite soll erreichbar bleiben). */
async function withinLimit(key: string, limit: number, windowS: number): Promise<boolean> {
  const { data, error } = await admin.rpc("hit_rate_limit", { p_key: key, p_limit: limit, p_window_seconds: windowS });
  if (error) {
    console.error("rate limit:", error.message);
    return true;
  }
  return data === true;
}

async function summarize(offers: Offer[], alter: number | undefined, ort: string | undefined, q?: string): Promise<string> {
  if (!anthropic || offers.length === 0) return fallbackSummary(offers, alter);

  // Cache nur ohne freie Suche: Freitext wird weder gecacht noch gespeichert.
  const hash = await offersHash(offers);
  // Cache-Schluessel: ohne Alter/Ort stehen -1 bzw. '' fuer "alle"
  const cacheAlter = alter ?? -1;
  const cacheOrt = ort ?? "";
  if (!q) {
    const cached = await admin.rpc("get_cached_summary", {
      p_alter: cacheAlter, p_ort: cacheOrt, p_offers_hash: hash, p_max_age_seconds: CACHE_MAX_AGE_S,
    });
    if (!cached.error && typeof cached.data === "string" && cached.data) return cached.data;
  }

  if (!(await withinLimit("global:ai", AI_DAILY_LIMIT, 24 * 60 * 60))) return fallbackSummary(offers, alter);

  try {
    const text = await aiSummary(anthropic, offers, alter, q);
    if (!text) return fallbackSummary(offers, alter);
    if (!q) {
      const put = await admin.rpc("put_cached_summary", { p_alter: cacheAlter, p_ort: cacheOrt, p_offers_hash: hash, p_summary: text });
      if (put.error) console.error("cache:", put.error.message);
    }
    return text;
  } catch (err) {
    if (err instanceof Anthropic.RateLimitError) console.error("anthropic: rate limit");
    else if (err instanceof Anthropic.APIError) console.error(`anthropic ${err.status}:`, err.message);
    else console.error("anthropic:", err);
    return fallbackSummary(offers, alter);
  }
}

Deno.serve(async (req) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: corsHeaders(origin) });
  if (req.method !== "POST") return json({ error: "Nur POST." }, 405, origin);
  if (origin && !allowedOrigins.includes(origin)) return json({ error: "Herkunft nicht erlaubt." }, 403, origin);

  // Rate-Limit pro IP. Gespeichert wird nur ein Hash, der sich taeglich aendert (nicht ueber Tage verknuepfbar).
  const ip = req.headers.get("x-forwarded-for")?.split(",")[0].trim() || "unknown";
  const day = new Date().toISOString().slice(0, 10);
  if (!(await withinLimit(`ip:${await sha256(`${day}:${ip}`)}`, IP_LIMIT, IP_WINDOW_S))) {
    return json({ error: "Zu viele Anfragen. Bitte versuche es in ein paar Minuten noch einmal." }, 429, origin);
  }

  let body: unknown;
  try {
    body = await req.json();
  } catch {
    return json({ error: "Ungültige Anfrage." }, 400, origin);
  }
  const input = parseInput(body);
  if ("error" in input) return json(input, 400, origin);

  const { data, error } = await db.rpc("search_offers", {
    p_alter: input.alter ?? null,
    p_ort: input.ort ?? null,
    p_limit: input.kosten ? MAX_OFFERS_BEFORE_FILTER : MAX_OFFERS,
  });
  if (error) {
    console.error("search:", error.message);
    return json({ error: "Suche fehlgeschlagen." }, 500, origin);
  }
  const offers = ((data ?? []) as Offer[]).filter((o) => matchesKosten(o, input.kosten)).slice(0, MAX_OFFERS);
  const summary = await summarize(offers, input.alter, input.ort, input.q);
  return json({ summary, offers }, 200, origin);
});
