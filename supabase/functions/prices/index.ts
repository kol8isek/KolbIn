// Serverová funkce prices: poslední ceny aktiv z EODHD do společné mezipaměti
// (tabulka price_history) a jejich vrácení aplikaci.
//
// Aplikace ji volá jen pro aktiva, jejichž cena v tabulce chybí nebo je starší než
// 15 minut. Funkce se na EODHD obrátí, jen když v tabulce chybí čerstvá data:
//   - aktivum bez historie (nebo jen s testovacími cenami): stáhne jednou celou
//     historii od roku 2020, potom se už stahuje jen to, co chybí,
//   - první dotaz dne: doplní chybějící dny a znovu stáhne poslední týden, protože cena
//     uložená během obchodního dne ještě nebyla zavírací,
//   - aktuální ceny: jedním dávkovým dotazem pro všechna zastaralá aktiva
//     (dnešní řádek se během obchodního dne přepisuje poslední známou cenou).
// Každé volání se započítá do denního limitu uživatele (tabulka api_usage).
// Poslední ceny všech aktiv se z tabulky čtou jedním dotazem.
//
// Tajné proměnné: EODHD_API_KEY (klíč k EODHD). Adresu a tajný klíč projektu
// předává Supabase sama.

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

const EODHD_URL = "https://eodhd.com/api";
const HISTORY_FROM = "2020-01-01"; // od kdy se stahuje historie
const FRESH_MINUTES = 15; // jak dlouho je cena čerstvá
const DAILY_LIMIT = 300; // kolik volání smí jeden uživatel za den
const MAX_ASSETS = 50; // kolik aktiv najednou
const BATCH_SIZE = 15; // kolik tickerů v jednom dávkovém dotazu na EODHD
const REFRESH_DAYS = 7; // kolik posledních dní se jednou denně stáhne znovu
const LOOKBACK_DAYS = 14; // jak daleko do minulosti se hledá poslední cena (jako v aplikaci)

type Asset = { id_asset: number; symbol: string; exchange: string | null };

// Řádek tabulky price_history.
type Price = {
  id_asset: number;
  price_date: string; // „2026-12-01“
  close_price: number;
  source: string;
  fetched_at: string;
};

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return Response.json({ error: "Použijte metodu POST." }, { status: 405 });
  }

  const admin = adminClient();

  // Kdo volá: přihlašovací token uživatele v hlavičce Authorization.
  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const { data: userData } = await admin.auth.getUser(token);
  if (!userData?.user) {
    return Response.json({ error: "Přihlášení neplatí." }, { status: 401 });
  }

  // Seznam aktiv: {"asset_ids": [1, 5, 8]}
  let assetIds: number[] = [];
  try {
    const body = await req.json();
    assetIds = (body?.asset_ids ?? []).filter((id: unknown) => Number.isInteger(id)).slice(0, MAX_ASSETS);
  } catch {
    // Chybné tělo = prázdný seznam.
  }
  if (assetIds.length === 0) {
    return Response.json({ error: "Chybí seznam aktiv." }, { status: 400 });
  }

  let allowed: boolean;
  try {
    allowed = await countRequest(admin, userData.user.id, "prices", DAILY_LIMIT);
  } catch (error) {
    console.error(error);
    return Response.json({ error: "Ceny teď nejde stáhnout." }, { status: 500 });
  }
  if (!allowed) {
    return Response.json(
      { error: "Dnešní limit dotazů na ceny je vyčerpaný. Zkuste to prosím zítra." },
      { status: 429 },
    );
  }

  const apiKey = Deno.env.get("EODHD_API_KEY");
  if (!apiKey) {
    console.error("Chybí tajná proměnná EODHD_API_KEY.");
    return Response.json({ error: "Ceny teď nejde stáhnout." }, { status: 500 });
  }

  try {
    const { data: assets, error } = await admin
      .from("asset")
      .select("id_asset, symbol, exchange")
      .in("id_asset", assetIds);
    if (error) throw new Error(error.message);

    // Poslední uložená cena každého aktiva (jeden dotaz pro všechna).
    const latest = await latestPrices(admin, assetIds);

    // Zastaralá aktiva: bez ceny, jen s testovací cenou, nebo cena starší než 15 minut.
    const freshSince = Date.now() - FRESH_MINUTES * 60 * 1000;
    const stale = (assets as Asset[]).filter((asset) => {
      const row = latest.get(asset.id_asset);
      return !row || row.source === "test" || Date.parse(row.fetched_at) < freshSince;
    });

    // Historie: jednou celá, potom při prvním dotazu dne chybějící dny a poslední týden.
    // Aktivum, které nemá cenu ani za posledních 14 dní, se bere jako aktivum bez
    // historie – stáhne se celá znovu (u EODHD to stojí stejně jako kratší úsek).
    for (const asset of stale) {
      const row = latest.get(asset.id_asset);
      let saved: Price | null = null;
      if (!row || row.source === "test") {
        saved = await saveHistory(admin, apiKey, asset, HISTORY_FROM);
        if (saved) {
          // Testovací ceny se nahradí skutečnými.
          await admin.from("price_history").delete().eq("id_asset", asset.id_asset).eq("source", "test");
        }
      } else if (isoDay(new Date(row.fetched_at)) < todayIso()) {
        saved = await saveHistory(admin, apiKey, asset, addDays(row.price_date, -REFRESH_DAYS));
      }
      if (saved) latest.set(asset.id_asset, saved);
    }

    // Aktuální ceny dávkově (EODHD real-time, zpožděné asi o 15 minut).
    await saveCurrentPrices(admin, apiKey, stale, latest);

    // Odpověď: poslední cena každého požadovaného aktiva (znovu jedním dotazem).
    const prices = [...(await latestPrices(admin, assetIds)).values()].map((row) => ({
      id_asset: row.id_asset,
      price_date: row.price_date,
      close_price: row.close_price,
    }));
    return Response.json({ prices });
  } catch (error) {
    console.error("Stažení cen selhalo:", error);
    return Response.json({ error: "Ceny se nepodařilo stáhnout." }, { status: 502 });
  }
});

// Klient s tajným klíčem projektu (obchází RLS, smí zapisovat do mezipaměti).
function adminClient(): SupabaseClient {
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  const secretKey = secretKeys
    ? JSON.parse(secretKeys)["default"]
    : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  return createClient(Deno.env.get("SUPABASE_URL")!, secretKey!);
}

// Započítá volání do api_usage. Vrátí false, když je dnešní limit vyčerpaný.
// Počítá databázová funkce count_api_request (supabase/sql/005) jedním příkazem,
// takže ani dvě souběžná volání limit nepřekročí.
async function countRequest(admin: SupabaseClient, userId: string, service: string, limit: number) {
  const { data, error } = await admin.rpc("count_api_request", {
    p_user_id: userId,
    p_service: service,
    p_limit: limit,
  });
  if (error) throw new Error(`Započítání dotazu: ${error.message}`);
  return data === true;
}

// Poslední cena každého z aktiv za posledních 14 dní – jeden dotaz pro všechna aktiva.
// Řádky jsou od nejnovějšího dne, ke každému aktivu se vezme první. Aktivum bez ceny
// v tomhle období ve výsledku chybí. (50 aktiv × 14 dní se vejde do 1000 řádků,
// které server vrátí najednou.)
async function latestPrices(admin: SupabaseClient, assetIds: number[]) {
  const { data, error } = await admin
    .from("price_history")
    .select("id_asset, price_date, close_price, source, fetched_at")
    .in("id_asset", assetIds)
    .gte("price_date", addDays(todayIso(), -LOOKBACK_DAYS))
    .order("price_date", { ascending: false });
  if (error) throw new Error(error.message);
  const latest = new Map<number, Price>();
  for (const row of data as Price[]) {
    if (!latest.has(row.id_asset)) latest.set(row.id_asset, row);
  }
  return latest;
}

// Stáhne denní ceny aktiva od zadaného dne a uloží je. Vrátí nejnovější z nich,
// nebo null, když EODHD žádnou nemá.
async function saveHistory(
  admin: SupabaseClient,
  apiKey: string,
  asset: Asset,
  from: string,
): Promise<Price | null> {
  const symbol = encodeURIComponent(ticker(asset));
  const response = await fetch(`${EODHD_URL}/eod/${symbol}?api_token=${apiKey}&fmt=json&from=${from}`);
  if (!response.ok) {
    console.error(`EODHD historie ${ticker(asset)}: ${response.status}`);
    return null;
  }
  // Dny jsou od nejstaršího.
  const days: { date: string; close: number }[] = await response.json();
  const fetchedAt = new Date().toISOString();
  const rows: Price[] = days
    .filter((day) => typeof day.close === "number")
    .map((day) => ({
      id_asset: asset.id_asset,
      price_date: day.date,
      close_price: day.close,
      source: "eodhd",
      fetched_at: fetchedAt,
    }));
  for (let start = 0; start < rows.length; start += 1000) {
    const { error } = await admin
      .from("price_history")
      .upsert(rows.slice(start, start + 1000), { onConflict: "id_asset,price_date" });
    if (error) throw new Error(error.message);
  }
  return rows.at(-1) ?? null;
}

// Aktuální ceny zastaralých aktiv: jeden dotaz na EODHD pro až 15 tickerů.
// Když dávka selže (např. jeden ticker klíč nepokrývá), zkusí se tickery po jednom.
// latest = poslední uložená cena každého aktiva.
async function saveCurrentPrices(
  admin: SupabaseClient,
  apiKey: string,
  assets: Asset[],
  latest: Map<number, Price>,
) {
  const quotes: { code: string; timestamp: number; close: number | string }[] = [];
  for (let start = 0; start < assets.length; start += BATCH_SIZE) {
    const batch = assets.slice(start, start + BATCH_SIZE);
    const batchQuotes = await fetchQuotes(apiKey, batch.map(ticker));
    if (batchQuotes) {
      quotes.push(...batchQuotes);
    } else if (batch.length > 1) {
      for (const asset of batch) {
        quotes.push(...((await fetchQuotes(apiKey, [ticker(asset)])) ?? []));
      }
    }
  }

  const fetchedAt = new Date().toISOString();
  const rows = quotes
    // „NA“ = cena není k dispozici.
    .filter((quote) => typeof quote.close === "number" && typeof quote.timestamp === "number")
    .flatMap((quote): Price[] => {
      const asset = assets.find((item) => ticker(item) === quote.code);
      if (!asset) return [];
      // Den obchodu podle času poslední ceny (UTC).
      const date = isoDay(new Date(quote.timestamp * 1000));
      const stored = latest.get(asset.id_asset);
      if (stored && isClosingPrice(stored) && date <= stored.price_date) {
        // Od zavření burzy se neobchodovalo: zavírací cena se nepřepisuje, jen se u ní
        // obnoví čas stažení, aby se na EODHD 15 minut nikdo neptal znovu.
        return [{ ...stored, fetched_at: fetchedAt }];
      }
      return [{
        id_asset: asset.id_asset,
        price_date: date,
        close_price: quote.close as number,
        source: "eodhd",
        fetched_at: fetchedAt,
      }];
    });
  if (rows.length > 0) {
    const { error } = await admin.from("price_history").upsert(rows, { onConflict: "id_asset,price_date" });
    if (error) throw new Error(error.message);
  }
}

// Dotaz na aktuální ceny. Vrátí null, když EODHD odpoví chybou.
async function fetchQuotes(apiKey: string, tickers: string[]) {
  if (tickers.length === 0) return [];
  const [first, ...others] = tickers.map(encodeURIComponent);
  const extra = others.length > 0 ? `&s=${others.join(",")}` : "";
  const response = await fetch(`${EODHD_URL}/real-time/${first}?api_token=${apiKey}&fmt=json${extra}`);
  if (!response.ok) {
    console.error(`EODHD aktuální ceny ${tickers.join(",")}: ${response.status}`);
    return null;
  }
  const data = await response.json();
  // Pro jeden ticker vrací EODHD objekt, pro více tickerů pole.
  return Array.isArray(data) ? data : [data];
}

// Symbol pro EODHD: TICKER.BURZA, např. AAPL.US nebo BTC-USD.CC.
function ticker(asset: Asset) {
  return `${asset.symbol}.${asset.exchange ?? "US"}`;
}

// Je to skutečná zavírací cena? Ano, když se stáhla až po skončení dne obchodu.
// Cena stažená ještě ten den se může změnit.
function isClosingPrice(price: Price) {
  return price.source !== "test" && isoDay(new Date(price.fetched_at)) > price.price_date;
}

// Den v UTC jako text „2026-12-01“. Takové texty jdou porovnávat pomocí < a >.
function isoDay(date: Date) {
  return date.toISOString().slice(0, 10);
}

function todayIso() {
  return isoDay(new Date());
}

function addDays(day: string, count: number) {
  const date = new Date(`${day}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + count);
  return isoDay(date);
}
