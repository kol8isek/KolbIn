// Serverová funkce intraday: ceny aktiv v průběhu posledního obchodního dne pro graf 1D
// (tabulka price_intraday).
//
// Rozhraní EODHD pro průběh dne (intraday) má data až několik hodin po skončení
// obchodování, u kryptoměn se zpožděním i 8 hodin. Dnešní průběh si proto server
// skládá sám: plánovač (pg_cron, soubor supabase/sql/006) funkci volá každých 15 minut
// a ta uloží aktuální cenu (rozhraní real-time, zpožděné asi o 15 minut) každého
// aktiva, které si někdo za poslední týden otevřel v grafu 1D a které už má doplněný
// poslední obchodní den.
//
// Funkci volají dva:
//   - aplikace {"asset_ids": [1, 5]} s přihlášením uživatele: aktiva označí jako
//     otevřená v 1D (sloupec asset.intraday_requested_at), aktivum, které ještě žádné
//     ceny nemá, doplní posledním ukončeným obchodním dnem z rozhraní intraday a vrátí
//     uložené ceny. Započítá se do denního limitu uživatele (tabulka api_usage),
//   - plánovač {"collect": true} s tajným klíčem projektu v hlavičce apikey.
//
// V tabulce zůstává jen poslední obchodní den každého aktiva: u akcií, ETF a fondů
// souvislý úsek cen bez mezery delší než 4 hodiny (přes noc se neobchoduje), u kryptoměn
// posledních 24 hodin (obchodují se nepřetržitě).
//
// Šetření dotazy na EODHD: cena akcie se kontroluje každých 15 minut, jen když se
// s ní obchoduje (poslední cena je mladší než 75 minut, nebo je doba, kdy se s ní
// obchodovalo minule). Jinak jen jednou za hodinu, aby se poznalo otevření burzy.
//
// Tajné proměnné: EODHD_API_KEY (klíč k EODHD). Adresu a tajný klíč projektu
// předává Supabase sama.

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

const EODHD_URL = "https://eodhd.com/api";
const DAILY_LIMIT = 100; // kolik volání smí jeden uživatel za den
const MAX_ASSETS = 50; // kolik aktiv najednou
const BATCH_SIZE = 15; // kolik tickerů v jednom dávkovém dotazu na EODHD
const STEP_MINUTES = 15; // krok grafu 1D
const FILL_DAYS = 7; // jak daleko do minulosti se hledá poslední ukončený obchodní den
const SESSION_GAP_HOURS = 4; // delší mezera mezi cenami = začal nový obchodní den
const CRYPTO_HOURS = 24; // kolik hodin cen se drží u kryptoměn
const OPEN_MINUTES = 75; // poslední cena mladší než tohle = s aktivem se obchoduje
const CLOSE_MARGIN_MINUTES = 45; // jak dlouho po minulém konci obchodování se ještě kontroluje

const HOUR = 3600; // sekund v hodině
const DAY = 24 * HOUR;

type Asset = { id_asset: number; symbol: string; exchange: string | null; asset_type: string };
// Aktivum ze seznamu pro plánovač: první a poslední uložený okamžik („2026-12-04T21:00:00+00:00“).
type CollectedAsset = Asset & { first_time: string | null; last_time: string | null };
// Cena v okamžiku; time je unixový čas v sekundách (UTC).
type Point = { time: number; price: number };
// 5minutová svíčka z rozhraní intraday (timestamp = začátek svíčky).
type Bar = { timestamp: number; open: number | null; close: number | null };
// Aktuální cena z rozhraní real-time („NA“, když cena není k dispozici).
type Quote = { code: string; timestamp: number | string; close: number | string };
// Řádek tabulky price_intraday, jak ho dostane aplikace.
type StoredRow = { id_asset: number; price_time: string; price: number };

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return Response.json({ error: "Použijte metodu POST." }, { status: 405 });
  }

  let body: { asset_ids?: unknown[]; collect?: boolean } = {};
  try {
    body = await req.json();
  } catch {
    // Chybné tělo = prázdný požadavek.
  }

  const apiKey = Deno.env.get("EODHD_API_KEY");
  if (!apiKey) {
    console.error("Chybí tajná proměnná EODHD_API_KEY.");
    return Response.json({ error: "Ceny teď nejde stáhnout." }, { status: 500 });
  }
  const admin = adminClient();

  // Plánovač: uloží aktuální ceny.
  if (body?.collect === true) {
    if (!isScheduler(req)) {
      return Response.json({ error: "Ukládání cen smí spouštět jen plánovač." }, { status: 401 });
    }
    try {
      return Response.json({ saved: await collect(admin, apiKey) });
    } catch (error) {
      console.error("Uložení cen během dne selhalo:", error);
      return Response.json({ error: "Ceny se nepodařilo uložit." }, { status: 502 });
    }
  }

  // Aplikace: kdo volá (přihlašovací token uživatele v hlavičce Authorization).
  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const { data: userData } = await admin.auth.getUser(token);
  if (!userData?.user) {
    return Response.json({ error: "Přihlášení neplatí." }, { status: 401 });
  }

  const assetIds = (body?.asset_ids ?? [])
    .filter((id): id is number => Number.isInteger(id))
    .slice(0, MAX_ASSETS);
  if (assetIds.length === 0) {
    return Response.json({ error: "Chybí seznam aktiv." }, { status: 400 });
  }

  let allowed: boolean;
  try {
    allowed = await countRequest(admin, userData.user.id, "intraday", DAILY_LIMIT);
  } catch (error) {
    console.error(error);
    return Response.json({ error: "Ceny teď nejde stáhnout." }, { status: 500 });
  }
  if (!allowed) {
    return Response.json(
      { error: "Dnešní limit dotazů na průběh dne je vyčerpaný. Zkuste to prosím zítra." },
      { status: 429 },
    );
  }

  try {
    // Aktiva otevřená v 1D: plánovač je teď týden obnovuje.
    const { error } = await admin
      .from("asset")
      .update({ intraday_requested_at: new Date().toISOString() })
      .in("id_asset", assetIds);
    if (error) throw new Error(error.message);

    // Aktiva, která ještě žádné ceny nemají, dostanou poslední ukončený obchodní den.
    let rows = await storedRows(admin, assetIds);
    const withPrices = new Set(rows.map((row) => row.id_asset));
    const missing = assetIds.filter((id) => !withPrices.has(id));
    if (missing.length > 0) {
      const { data: assets, error: assetError } = await admin
        .from("asset")
        .select("id_asset, symbol, exchange, asset_type")
        .in("id_asset", missing);
      if (assetError) throw new Error(assetError.message);
      for (const asset of assets as Asset[]) {
        await saveLastDay(admin, apiKey, asset);
      }
      rows = await storedRows(admin, assetIds);
    }
    return Response.json({ prices: rows });
  } catch (error) {
    console.error("Načtení cen během dne selhalo:", error);
    return Response.json({ error: "Ceny se nepodařilo stáhnout." }, { status: 502 });
  }
});

// MARK: Přihlášení a limity

// Tajné klíče projektu: hostovaná Supabase je má v SUPABASE_SECRET_KEYS,
// vlastní instalace na VPS ve starší proměnné SUPABASE_SERVICE_ROLE_KEY.
function secretKeys(): string[] {
  const keys = Deno.env.get("SUPABASE_SECRET_KEYS");
  return keys ? Object.values(JSON.parse(keys)) : [Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""];
}

// Klient s tajným klíčem projektu (obchází RLS, smí zapisovat do mezipaměti).
function adminClient(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, secretKeys()[0]);
}

// Volá plánovač? Ten posílá tajný klíč projektu v hlavičce apikey.
function isScheduler(req: Request): boolean {
  const callerKey = req.headers.get("apikey") ?? "";
  return callerKey !== "" && secretKeys().includes(callerKey);
}

// Započítá volání do api_usage. Vrátí false, když je dnešní limit vyčerpaný.
// Počítá databázová funkce count_api_request (supabase/sql/005) jedním příkazem.
async function countRequest(admin: SupabaseClient, userId: string, service: string, limit: number) {
  const { data, error } = await admin.rpc("count_api_request", {
    p_user_id: userId,
    p_service: service,
    p_limit: limit,
  });
  if (error) throw new Error(`Započítání dotazu: ${error.message}`);
  return data === true;
}

// MARK: Uložené ceny

// Uložené ceny aktiv od nejstarší. Server vrací nejvýš 1000 řádků najednou, proto se
// čte po stránkách (50 aktiv × 96 cen kryptoměny je až 4800 řádků).
async function storedRows(admin: SupabaseClient, assetIds: number[]): Promise<StoredRow[]> {
  const rows: StoredRow[] = [];
  const pageSize = 1000;
  while (true) {
    const { data, error } = await admin
      .from("price_intraday")
      .select("id_asset, price_time, price")
      .in("id_asset", assetIds)
      .order("id_asset")
      .order("price_time")
      .range(rows.length, rows.length + pageSize - 1);
    if (error) throw new Error(error.message);
    rows.push(...(data as StoredRow[]));
    if (data.length < pageSize) return rows;
  }
}

// Uloží ceny aktiva (cena ve stejném okamžiku se přepíše).
async function savePoints(admin: SupabaseClient, assetId: number, points: Point[]) {
  if (points.length === 0) return;
  const fetchedAt = new Date().toISOString();
  const rows = points.map((point) => ({
    id_asset: assetId,
    price_time: isoTime(point.time),
    price: point.price,
    fetched_at: fetchedAt,
  }));
  const { error } = await admin.from("price_intraday").upsert(rows, { onConflict: "id_asset,price_time" });
  if (error) throw new Error(error.message);
}

// Smaže ceny aktiva starší než daný okamžik.
async function deleteBefore(admin: SupabaseClient, assetId: number, time: number) {
  const { error } = await admin
    .from("price_intraday")
    .delete()
    .eq("id_asset", assetId)
    .lt("price_time", isoTime(time));
  if (error) throw new Error(error.message);
}

// MARK: Poslední ukončený obchodní den (rozhraní intraday)

// Aktivum, které ještě nemá žádné ceny: 5minutové svíčky za poslední týden, z nich
// ceny po 15 minutách a z nich poslední obchodní den. Stojí 5 dotazů na EODHD.
async function saveLastDay(admin: SupabaseClient, apiKey: string, asset: Asset) {
  const from = Math.floor(Date.now() / 1000) - FILL_DAYS * DAY;
  const symbol = encodeURIComponent(ticker(asset));
  const response = await fetch(`${EODHD_URL}/intraday/${symbol}?api_token=${apiKey}&interval=5m&fmt=json&from=${from}`);
  if (!response.ok) {
    console.error(`EODHD intraday ${ticker(asset)}: ${response.status}`);
    return;
  }
  const bars = await response.json();
  if (!Array.isArray(bars)) return;
  const points = lastDay(pointsFromBars(bars), asset.asset_type === "crypto");
  await savePoints(admin, asset.id_asset, points);
}

// Svíčky → ceny po 15 minutách. Svíčka, která začíná v celou čtvrthodinu (14:30, 14:45…),
// dá svou otevírací cenu – to je cena přesně v tu chvíli. Poslední svíčka navíc dá
// zavírací cenu na svém konci, pokud sama nezačíná v celou čtvrthodinu.
// Neúplné svíčky (bez ceny) se vynechají.
function pointsFromBars(bars: Bar[]): Point[] {
  const complete = bars
    .filter((bar) => typeof bar.timestamp === "number" && typeof bar.open === "number" &&
      typeof bar.close === "number")
    .sort((a, b) => a.timestamp - b.timestamp);
  const step = STEP_MINUTES * 60;
  const points: Point[] = complete
    .filter((bar) => bar.timestamp % step === 0)
    .map((bar) => ({ time: bar.timestamp, price: bar.open as number }));
  const last = complete.at(-1);
  if (last && last.timestamp % step !== 0) {
    points.push({ time: last.timestamp + 5 * 60, price: last.close as number });
  }
  return points;
}

// Poslední obchodní den z cen seřazených od nejstarší: u kryptoměn posledních 24 hodin,
// u ostatních souvislý úsek na konci, ve kterém mezi cenami není mezera delší než 4 hodiny
// (polední přestávka v Asii je kratší, noc delší).
function lastDay(points: Point[], isCrypto: boolean): Point[] {
  const last = points.at(-1);
  if (!last) return [];
  if (isCrypto) {
    return points.filter((point) => point.time > last.time - CRYPTO_HOURS * HOUR);
  }
  let start = points.length - 1;
  while (start > 0 && points[start].time - points[start - 1].time <= SESSION_GAP_HOURS * HOUR) {
    start--;
  }
  return points.slice(start);
}

// MARK: Plánovač (rozhraní real-time)

// Aktuální ceny aktiv otevřených v 1D za poslední týden, dávkově po 15 tickerech.
// Vrátí, kolik cen uložil.
async function collect(admin: SupabaseClient, apiKey: string): Promise<number> {
  const { data, error } = await admin.rpc("intraday_collect_list");
  if (error) throw new Error(`Seznam aktiv: ${error.message}`);
  const now = Math.floor(Date.now() / 1000);
  const due = (data as CollectedAsset[]).filter((asset) => isDue(asset, now));

  let saved = 0;
  for (let start = 0; start < due.length; start += BATCH_SIZE) {
    const batch = due.slice(start, start + BATCH_SIZE);
    const quotes: Quote[] = [];
    const batchQuotes = await fetchQuotes(apiKey, batch.map(ticker));
    if (batchQuotes) {
      quotes.push(...batchQuotes);
    } else if (batch.length > 1) {
      // Dávka selhala (např. jeden ticker klíč nepokrývá): tickery po jednom.
      for (const asset of batch) {
        quotes.push(...((await fetchQuotes(apiKey, [ticker(asset)])) ?? []));
      }
    }
    for (const quote of quotes) {
      const asset = batch.find((item) => ticker(item) === quote.code);
      if (asset) saved += await saveQuote(admin, asset, quote);
    }
  }
  return saved;
}

// Má se cena aktiva zkontrolovat teď? Aktivum bez cen ne: den mu doplní aplikace přes
// rozhraní intraday, až si ho někdo otevře v 1D. Bez tarifu s cenami během dne se tak
// plánovač na EODHD vůbec neptá. Kryptoměny vždy. Ostatní, když se s nimi obchoduje:
// poslední cena je mladší než 75 minut, nebo je doba, kdy se s nimi obchodovalo minule
// (o víkendu ne). Jinak jen v celou hodinu – tak se pozná i otevření burzy po víkendu,
// po svátku nebo po změně času.
function isDue(asset: CollectedAsset, now: number): boolean {
  if (!asset.first_time || !asset.last_time) return false;
  if (asset.asset_type === "crypto") return true;
  const last = toSeconds(asset.last_time);
  if (now - last <= OPEN_MINUTES * 60) return true;
  if (new Date(now * 1000).getUTCMinutes() < STEP_MINUTES) return true;
  return !isWeekend(now) && isTradingTime(now, toSeconds(asset.first_time), last);
}

// Je teď (podle hodin a minut v UTC) mezi začátkem a koncem minulého obchodního dne?
// Kontroluje se až 45 minut po konci, protože ceny jsou zpožděné. Úsek může přecházet
// přes půlnoc UTC (burzy v Austrálii začínají večer předchozího dne podle UTC).
function isTradingTime(now: number, first: number, last: number): boolean {
  const time = now % DAY; // sekunda dne v UTC
  const start = first % DAY;
  const end = (last + CLOSE_MARGIN_MINUTES * 60) % DAY;
  return start <= end ? time >= start && time <= end : time >= start || time <= end;
}

// Víkend podle UTC: sobota a neděle do 20:00, kdy už je pondělí v Austrálii a Asii.
function isWeekend(now: number): boolean {
  const date = new Date(now * 1000);
  const weekday = date.getUTCDay(); // 0 = neděle, 6 = sobota
  return weekday === 6 || (weekday === 0 && date.getUTCHours() < 20);
}

// Uloží aktuální cenu aktiva. Vrátí počet uložených cen (0 nebo 1).
async function saveQuote(admin: SupabaseClient, asset: CollectedAsset, quote: Quote): Promise<number> {
  // „NA“ = cena není k dispozici.
  if (typeof quote.timestamp !== "number" || typeof quote.close !== "number") return 0;
  const time = quote.timestamp;
  const last = asset.last_time ? toSeconds(asset.last_time) : null;
  // Od poslední uložené ceny se neobchodovalo (burza je zavřená).
  if (last !== null && time <= last) return 0;

  if (asset.asset_type === "crypto") {
    // Kryptoměny se obchodují nepřetržitě: drží se posledních 24 hodin.
    await deleteBefore(admin, asset.id_asset, time - CRYPTO_HOURS * HOUR);
  } else if (last !== null && time - last > SESSION_GAP_HOURS * HOUR) {
    // Začal nový obchodní den: předchozí den se smaže.
    await deleteBefore(admin, asset.id_asset, time);
  }
  await savePoints(admin, asset.id_asset, [{ time, price: quote.close }]);
  return 1;
}

// Dotaz na aktuální ceny (1 dotaz EODHD za každý ticker). Vrátí null, když EODHD
// odpoví chybou.
async function fetchQuotes(apiKey: string, tickers: string[]): Promise<Quote[] | null> {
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

// MARK: Pomocné funkce

// Symbol pro EODHD: TICKER.BURZA, např. AAPL.US nebo BTC-USD.CC.
function ticker(asset: Asset) {
  return `${asset.symbol}.${asset.exchange ?? "US"}`;
}

// Text z databáze („2026-12-04T21:00:00+00:00“) → unixový čas v sekundách.
function toSeconds(text: string): number {
  return Math.floor(Date.parse(text) / 1000);
}

// Unixový čas v sekundách → text pro databázi („2026-12-04T21:00:00.000Z“).
function isoTime(seconds: number): string {
  return new Date(seconds * 1000).toISOString();
}
