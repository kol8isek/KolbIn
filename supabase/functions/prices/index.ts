// Serverová funkce prices: poslední ceny aktiv z EODHD do společné mezipaměti
// (tabulka price_history) a jejich vrácení aplikaci.
//
// Aplikace ji volá jen pro aktiva, jejichž cena v tabulce chybí nebo je starší než
// 15 minut. Funkce se na EODHD obrátí, jen když v tabulce chybí čerstvá data:
//   - aktivum bez historie (nebo jen s testovacími cenami): stáhne jednou celou
//     historii od roku 2020, potom se už stahuje jen to, co chybí,
//   - chybějící dny od poslední uložené ceny: doplní je,
//   - aktuální ceny: jedním dávkovým dotazem pro všechna zastaralá aktiva
//     (dnešní řádek se během obchodního dne přepisuje poslední známou cenou).
// Každé volání se započítá do denního limitu uživatele (tabulka api_usage).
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

type Asset = { id_asset: number; symbol: string; exchange: string | null };
type Price = { id_asset: number; price_date: string; close_price: number };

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

  if (!(await countRequest(admin, userData.user.id, "prices", DAILY_LIMIT))) {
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

    // Poslední uložená cena každého aktiva.
    const latest = new Map<number, Price & { fetched_at: string; source: string }>();
    for (const asset of assets as Asset[]) {
      const { data } = await admin
        .from("price_history")
        .select("id_asset, price_date, close_price, fetched_at, source")
        .eq("id_asset", asset.id_asset)
        .order("price_date", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (data) latest.set(asset.id_asset, data);
    }

    // Zastaralá aktiva: bez ceny, jen s testovací cenou, nebo cena starší než 15 minut.
    const freshSince = Date.now() - FRESH_MINUTES * 60 * 1000;
    const stale = (assets as Asset[]).filter((asset) => {
      const row = latest.get(asset.id_asset);
      return !row || row.source === "test" || Date.parse(row.fetched_at) < freshSince;
    });

    // Historie: jednou celá, potom jen chybějící dny.
    for (const asset of stale) {
      const row = latest.get(asset.id_asset);
      if (!row || row.source === "test") {
        const saved = await saveHistory(admin, apiKey, asset, HISTORY_FROM);
        if (saved) {
          // Testovací ceny se nahradí skutečnými.
          await admin.from("price_history").delete().eq("id_asset", asset.id_asset).eq("source", "test");
        }
      } else if (row.price_date < lastExpectedDay(asset)) {
        await saveHistory(admin, apiKey, asset, addDays(row.price_date, 1));
      }
    }

    // Aktuální ceny dávkově (EODHD real-time, zpožděné asi o 15 minut).
    await saveCurrentPrices(admin, apiKey, stale);

    // Odpověď: poslední cena každého požadovaného aktiva.
    const prices: Price[] = [];
    for (const asset of assets as Asset[]) {
      const { data } = await admin
        .from("price_history")
        .select("id_asset, price_date, close_price")
        .eq("id_asset", asset.id_asset)
        .order("price_date", { ascending: false })
        .limit(1)
        .maybeSingle();
      if (data) prices.push(data);
    }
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
async function countRequest(admin: SupabaseClient, userId: string, service: string, limit: number) {
  const today = todayIso();
  const { data } = await admin
    .from("api_usage")
    .select("request_count")
    .eq("user_id", userId)
    .eq("usage_date", today)
    .eq("service", service)
    .maybeSingle();
  const count = data?.request_count ?? 0;
  if (count >= limit) return false;
  await admin
    .from("api_usage")
    .upsert({ user_id: userId, usage_date: today, service, request_count: count + 1 });
  return true;
}

// Stáhne denní ceny aktiva od zadaného dne a uloží je. Vrátí počet uložených dní.
async function saveHistory(admin: SupabaseClient, apiKey: string, asset: Asset, from: string) {
  const url = `${EODHD_URL}/eod/${ticker(asset)}?api_token=${apiKey}&fmt=json&from=${from}`;
  const response = await fetch(url);
  if (!response.ok) {
    console.error(`EODHD historie ${ticker(asset)}: ${response.status}`);
    return 0;
  }
  const days: { date: string; close: number }[] = await response.json();
  const fetchedAt = new Date().toISOString();
  const rows = days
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
  return rows.length;
}

// Aktuální ceny zastaralých aktiv: jeden dotaz na EODHD pro až 15 tickerů.
// Když dávka selže (např. jeden ticker klíč nepokrývá), zkusí se tickery po jednom.
async function saveCurrentPrices(admin: SupabaseClient, apiKey: string, assets: Asset[]) {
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
    .flatMap((quote) => {
      const asset = assets.find((item) => ticker(item) === quote.code);
      if (!asset) return [];
      return [{
        id_asset: asset.id_asset,
        // Den obchodu podle času poslední ceny (UTC).
        price_date: new Date(quote.timestamp * 1000).toISOString().slice(0, 10),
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
  const [first, ...others] = tickers;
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

function todayIso() {
  return new Date().toISOString().slice(0, 10);
}

function addDays(isoDate: string, days: number) {
  const date = new Date(`${isoDate}T00:00:00Z`);
  date.setUTCDate(date.getUTCDate() + days);
  return date.toISOString().slice(0, 10);
}

// Poslední den před dneškem, za který by už měla být uložená cena: u kryptoměn
// (obchodují se každý den) včerejšek, u ostatních poslední pracovní den.
// Svátky se neřeší – kvůli nim se nanejvýš jednou zbytečně zeptá EODHD.
function lastExpectedDay(asset: Asset) {
  let day = addDays(todayIso(), -1);
  if (asset.exchange === "CC") return day;
  while ([0, 6].includes(new Date(`${day}T00:00:00Z`).getUTCDay())) {
    day = addDays(day, -1);
  }
  return day;
}
