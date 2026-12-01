// Serverová funkce asset-search: hledání aktiv na burzách (EODHD) a jejich přidání
// do společného seznamu aktiv (tabulka asset).
//
// Dvě použití:
//   {"query": "nvidia"}                          → seznam nalezených aktiv (nic se neukládá)
//   {"add": {"code": "NVDA", "exchange": "US"}}  → aktivum se přidá do tabulky asset
//                                                   a funkce ho vrátí
// Při přidání se údaje znovu vezmou z EODHD, ne od aplikace, aby do společného
// seznamu nikdo nevložil chybný řádek. Aktivum se pozná podle ISINu (kryptoměna podle
// symbolu a burzy) – když už v tabulce je, vrátí se to existující. FIGI se doplní
// z OpenFIGI. Každé volání se započítá do denního limitu uživatele (api_usage).
//
// Tajné proměnné: EODHD_API_KEY a nepovinně OPENFIGI_API_KEY (bez něj platí nižší
// limit OpenFIGI). Adresu a tajný klíč projektu předává Supabase sama.

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

const DAILY_LIMIT = 50; // kolik hledání smí jeden uživatel za den
const RESULT_LIMIT = 15; // kolik výsledků z EODHD

// Výsledek hledání v EODHD (názvy polí podle EODHD).
type SearchHit = {
  Code: string;
  Exchange: string;
  Name: string;
  Type: string;
  Currency: string;
  ISIN: string | null;
};

// Výsledek pro aplikaci.
type Result = {
  code: string;
  exchange: string;
  name: string;
  asset_type: string;
  currency: string;
  isin: string | null;
};

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return Response.json({ error: "Použijte metodu POST." }, { status: 405 });
  }

  const admin = adminClient();
  const token = req.headers.get("Authorization")?.replace("Bearer ", "") ?? "";
  const { data: userData } = await admin.auth.getUser(token);
  if (!userData?.user) {
    return Response.json({ error: "Přihlášení neplatí." }, { status: 401 });
  }

  let body: { query?: unknown; add?: { code?: unknown; exchange?: unknown } } = {};
  try {
    body = await req.json();
  } catch {
    // Chybné tělo se ohlásí níže.
  }

  if (!(await countRequest(admin, userData.user.id, "search", DAILY_LIMIT))) {
    return Response.json(
      { error: "Dnešní limit hledání na burzách je vyčerpaný. Zkuste to prosím zítra." },
      { status: 429 },
    );
  }

  const apiKey = Deno.env.get("EODHD_API_KEY");
  if (!apiKey) {
    console.error("Chybí tajná proměnná EODHD_API_KEY.");
    return Response.json({ error: "Hledání teď nejde použít." }, { status: 500 });
  }

  try {
    // Hledání.
    if (typeof body.query === "string" && body.query.trim().length >= 2) {
      const results = (await searchEodhd(apiKey, body.query.trim())).flatMap(toResult);
      return Response.json({ results });
    }

    // Přidání vybraného aktiva.
    const code = typeof body.add?.code === "string" ? body.add.code : "";
    const exchange = typeof body.add?.exchange === "string" ? body.add.exchange : "";
    if (code && exchange) {
      // Údaje se ověří u EODHD: hledá se podle tickeru a musí existovat přesně
      // tenhle ticker na téhle burze.
      const hit = (await searchEodhd(apiKey, code))
        .flatMap(toResult)
        .find((result) => result.code === code && result.exchange === exchange);
      if (!hit) {
        return Response.json({ error: "Aktivum se na burze nepodařilo najít." }, { status: 404 });
      }
      const asset = await addAsset(admin, hit);
      return Response.json({ asset });
    }

    return Response.json({ error: "Zadejte aspoň dva znaky." }, { status: 400 });
  } catch (error) {
    console.error("Hledání aktiv selhalo:", error);
    return Response.json({ error: "Hledání se nepodařilo. Zkuste to prosím znovu." }, { status: 502 });
  }
});

// Klient s tajným klíčem projektu (obchází RLS, smí vkládat aktiva).
function adminClient(): SupabaseClient {
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  const secretKey = secretKeys
    ? JSON.parse(secretKeys)["default"]
    : Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  return createClient(Deno.env.get("SUPABASE_URL")!, secretKey!);
}

// Započítá volání do api_usage. Vrátí false, když je dnešní limit vyčerpaný.
async function countRequest(admin: SupabaseClient, userId: string, service: string, limit: number) {
  const today = new Date().toISOString().slice(0, 10);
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

async function searchEodhd(apiKey: string, query: string): Promise<SearchHit[]> {
  const url = `https://eodhd.com/api/search/${encodeURIComponent(query)}?api_token=${apiKey}&fmt=json&limit=${RESULT_LIMIT}`;
  const response = await fetch(url);
  if (!response.ok) {
    throw new Error(`EODHD hledání: ${response.status}`);
  }
  return await response.json();
}

// Převod výsledku EODHD na aktivum aplikace. Typy, které aplikace nepodporuje
// (indexy, dluhopisy, měny mimo kryptoměny), se vynechají.
function toResult(hit: SearchHit): Result[] {
  let assetType: string | null = null;
  if (hit.Exchange === "CC") assetType = "crypto";
  else if (hit.Type === "Common Stock" || hit.Type === "Preferred Stock") assetType = "stock";
  else if (hit.Type === "ETF") assetType = "etf";
  else if (hit.Type === "FUND" || hit.Type === "Mutual Fund") assetType = "fund";
  if (!assetType || !hit.Code || !hit.Exchange || !hit.Currency) return [];
  return [{
    code: hit.Code,
    exchange: hit.Exchange,
    name: hit.Name ?? hit.Code,
    asset_type: assetType,
    currency: hit.Currency.toUpperCase(),
    // ISIN má vždy 12 znaků; cokoli jiného se bere jako chybějící.
    isin: hit.ISIN && hit.ISIN.length === 12 ? hit.ISIN : null,
  }];
}

// Přidá aktivum do tabulky asset, nebo vrátí to, které už tam je
// (stejný ISIN, u kryptoměn stejný symbol a burza).
async function addAsset(admin: SupabaseClient, hit: Result) {
  const existing = hit.isin
    ? await admin.from("asset").select().eq("isin", hit.isin).maybeSingle()
    : await admin.from("asset").select().eq("symbol", hit.code).eq("exchange", hit.exchange).maybeSingle();
  if (existing.data) return existing.data;

  const { data, error } = await admin
    .from("asset")
    .insert({
      isin: hit.isin,
      symbol: hit.code.slice(0, 20),
      name: hit.name.slice(0, 120),
      asset_type: hit.asset_type,
      currency: hit.currency.slice(0, 3),
      exchange: hit.exchange,
      figi: hit.isin ? await figiForIsin(hit.isin) : null,
    })
    .select()
    .single();
  if (error) throw new Error(error.message);
  return data;
}

// FIGI z OpenFIGI podle ISINu. Když se nepodaří, aktivum se uloží bez něj.
async function figiForIsin(isin: string): Promise<string | null> {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  const openFigiKey = Deno.env.get("OPENFIGI_API_KEY");
  if (openFigiKey) headers["X-OPENFIGI-APIKEY"] = openFigiKey;
  try {
    const response = await fetch("https://api.openfigi.com/v3/mapping", {
      method: "POST",
      headers,
      body: JSON.stringify([{ idType: "ID_ISIN", idValue: isin }]),
    });
    if (!response.ok) return null;
    const [result] = await response.json();
    const figi = result?.data?.[0]?.compositeFIGI ?? result?.data?.[0]?.figi;
    return typeof figi === "string" && figi.length === 12 ? figi : null;
  } catch {
    return null;
  }
}
