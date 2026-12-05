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
const RESULT_LIMIT = 15; // kolik výsledků z EODHD při hledání
const ADD_LIMIT = 500; // kolik výsledků se projde při přidání (víc EODHD nevrací)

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

  // Hledaný text, nebo ticker a burza přidávaného aktiva.
  let query = "";
  let code = "";
  let exchange = "";
  try {
    const body = await req.json();
    if (typeof body?.query === "string") query = body.query.trim();
    if (typeof body?.add?.code === "string") code = body.add.code;
    if (typeof body?.add?.exchange === "string") exchange = body.add.exchange;
  } catch {
    // Chybné tělo se ohlásí níže.
  }
  const isSearch = query.length >= 2;
  const isAdd = code !== "" && exchange !== "";
  // Kontrola před započítáním, aby chybný požadavek neubíral z denního limitu.
  if (!isSearch && !isAdd) {
    return Response.json({ error: "Zadejte aspoň dva znaky." }, { status: 400 });
  }

  let allowed: boolean;
  try {
    allowed = await countRequest(admin, userData.user.id, "search", DAILY_LIMIT);
  } catch (error) {
    console.error(error);
    return Response.json({ error: "Hledání teď nejde použít." }, { status: 500 });
  }
  if (!allowed) {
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
    if (isSearch) {
      const results = (await searchEodhd(apiKey, query, RESULT_LIMIT)).flatMap(toResult);
      return Response.json({ results });
    }

    // Přidání vybraného aktiva. Údaje se ověří u EODHD: hledá se podle tickeru a musí
    // existovat přesně tenhle ticker na téhle burze. Stejný nebo podobný ticker bývá na
    // mnoha burzách, proto se prochází víc výsledků než při hledání.
    const hit = (await searchEodhd(apiKey, code, ADD_LIMIT))
      .flatMap(toResult)
      .find((result) => result.code === code && result.exchange === exchange);
    if (!hit) {
      return Response.json({ error: "Aktivum se na burze nepodařilo najít." }, { status: 404 });
    }
    const asset = await addAsset(admin, hit);
    return Response.json({ asset });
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

async function searchEodhd(apiKey: string, query: string, limit: number): Promise<SearchHit[]> {
  const url = `https://eodhd.com/api/search/${encodeURIComponent(query)}?api_token=${apiKey}&fmt=json&limit=${limit}`;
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
  // Co by se nevešlo do tabulky asset, se nenabízí: uříznutý ticker by neměl cenu.
  if (hit.Code.length > 20 || hit.Exchange.length > 20 || hit.Currency.length !== 3) return [];
  return [{
    code: hit.Code,
    exchange: hit.Exchange,
    name: hit.Name ?? hit.Code,
    asset_type: assetType,
    currency: currencyCode(hit.Currency),
    // ISIN má vždy 12 znaků; cokoli jiného se bere jako chybějící.
    isin: hit.ISIN && hit.ISIN.length === 12 ? hit.ISIN : null,
  }];
}

// Kód měny velkými písmeny. Pence se někdy píší „GBp“ (malé p = setiny libry);
// prostým převodem na velká písmena by z nich byly libry a cena by vyšla 100× vyšší,
// proto se převedou na kód pencí GBX, se kterým aplikace počítá.
function currencyCode(currency: string): string {
  return currency === "GBp" ? "GBX" : currency.toUpperCase();
}

// Přidá aktivum do tabulky asset, nebo vrátí to, které už tam je.
async function addAsset(admin: SupabaseClient, hit: Result) {
  const existing = await findAsset(admin, hit);
  if (existing) return existing;

  const { data, error } = await admin
    .from("asset")
    .insert({
      isin: hit.isin,
      symbol: hit.code,
      name: hit.name.slice(0, 120),
      asset_type: hit.asset_type,
      currency: hit.currency,
      exchange: hit.exchange,
      figi: hit.isin ? await figiForIsin(hit.isin) : null,
    })
    .select()
    .single();
  if (!error) return data;

  // Mezitím mohl stejné aktivum přidat jiný uživatel – pak už v tabulce je.
  const added = await findAsset(admin, hit);
  if (added) return added;
  throw new Error(error.message);
}

// Najde aktivum v tabulce podle ISINu, jinak podle symbolu a burzy. Vrátí null, když tam není.
async function findAsset(admin: SupabaseClient, hit: Result) {
  if (hit.isin) {
    const { data } = await admin.from("asset").select().eq("isin", hit.isin).maybeSingle();
    if (data) return data;
  }
  let bySymbol = admin.from("asset").select().eq("symbol", hit.code).eq("exchange", hit.exchange);
  // Stejný symbol s jiným ISINem je jiné aktivum (ticker může převzít jiná firma).
  if (hit.isin) bySymbol = bySymbol.is("isin", null);
  const { data } = await bySymbol.maybeSingle();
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
