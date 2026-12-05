// Serverová funkce cnb-rates: stáhne kurzovní lístek ČNB do tabulky exchange_rate.
//
// Spouští ji plánovač (pg_cron, soubor supabase/sql/003) v pracovní dny po vyhlášení
// kurzů. Bez parametrů stáhne poslední vyhlášený denní lístek. Když plánovač pár dní
// neběžel (výpadek, uspaný vývojový projekt), doplní chybějící dny z ročních souborů.
// S parametrem {"from_year": 2020} stáhne celé roky od zadaného roku do dneška (první
// naplnění databáze) – ČNB pro to nabízí soubor s kurzy za celý rok.
//
// Volat ji smí jen ten, kdo zná tajný klíč projektu (posílá ho v hlavičce apikey).
// Aplikace ji nevolá: kurzy jen čte z tabulky exchange_rate.
// Rozhraní ČNB je veřejné, bez klíče a bez limitů.

import { createClient, SupabaseClient } from "npm:@supabase/supabase-js@2";

// Adresa kurzovního lístku ČNB (textový formát, oddělovač |, desetinná čárka).
const CNB_URL =
  "https://www.cnb.cz/cs/financni-trhy/devizovy-trh/kurzy-devizoveho-trhu/kurzy-devizoveho-trhu";

// Jeden řádek tabulky exchange_rate. Kurz se posílá jako text („22.526“), aby se
// desetinné číslo cestou nezkreslilo; databáze ho uloží jako numeric.
type RateRow = {
  currency_code: string;
  rate_date: string; // „2024-01-02“
  rate: string;
  amount: number; // za kolik jednotek měny kurz platí (1, 100, 1000)
  source: string;
  fetched_at: string;
};

Deno.serve(async (req) => {
  // Tajný klíč projektu: hostovaná Supabase ho má v SUPABASE_SECRET_KEYS,
  // vlastní instalace na VPS ve starší proměnné SUPABASE_SERVICE_ROLE_KEY.
  const secretKeys = Deno.env.get("SUPABASE_SECRET_KEYS");
  const allowedKeys: string[] = secretKeys
    ? Object.values(JSON.parse(secretKeys))
    : [Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? ""];
  const secretKey = allowedKeys[0];

  // Kdo funkci volá: plánovač posílá tajný klíč v hlavičce apikey.
  const callerKey = req.headers.get("apikey") ?? "";
  if (!callerKey || !allowedKeys.includes(callerKey)) {
    return Response.json({ error: "Funkci smí spouštět jen plánovač." }, { status: 401 });
  }

  // Parametry v těle požadavku (nepovinné).
  let fromYear: number | undefined;
  try {
    const body = await req.json();
    if (typeof body?.from_year === "number") {
      fromYear = body.from_year;
    }
  } catch {
    // Prázdné tělo = denní stažení.
  }

  try {
    // Čtení a zápis tajným klíčem (tabulka je pro uživatele jen ke čtení).
    const admin = createClient(Deno.env.get("SUPABASE_URL")!, secretKey);
    const rows: RateRow[] = [];
    if (fromYear) {
      // První naplnění: roky od from_year do letoška, každý rok jedním dotazem.
      const thisYear = new Date().getFullYear();
      for (let year = fromYear; year <= thisYear; year++) {
        rows.push(...parseYearFile(await download(`${CNB_URL}/rok.txt?rok=${year}`)));
      }
    } else {
      // Denní stažení: poslední vyhlášený lístek (o víkendu a ve svátek ten předchozí).
      const daily = parseDailyFile(await download(`${CNB_URL}/denni_kurz.txt`));
      rows.push(...daily);

      // Mezera: mezi posledním uloženým lístkem a dnešním chybí pracovní den.
      // Chybějící dny se vezmou z ročních souborů (u přelomu roku z obou).
      const newest = await newestRateDate(admin);
      const dailyDate = daily[0]?.rate_date;
      if (newest && dailyDate && hasWorkdayBetween(newest, dailyDate)) {
        for (let year = Number(newest.slice(0, 4)); year <= Number(dailyDate.slice(0, 4)); year++) {
          const yearRows = parseYearFile(await download(`${CNB_URL}/rok.txt?rok=${year}`));
          rows.push(...yearRows.filter((row) => row.rate_date > newest && row.rate_date < dailyDate));
        }
      }
    }

    // upsert: řádek se stejnou měnou a dnem se přepíše, jinak se vloží nový.
    const batchSize = 1000;
    for (let start = 0; start < rows.length; start += batchSize) {
      const { error } = await admin
        .from("exchange_rate")
        .upsert(rows.slice(start, start + batchSize), { onConflict: "currency_code,rate_date" });
      if (error) {
        throw new Error(error.message);
      }
    }

    const dates = rows.map((row) => row.rate_date).sort();
    return Response.json({ saved: rows.length, from: dates[0] ?? null, to: dates.at(-1) ?? null });
  } catch (error) {
    // Podrobnosti jsou v záznamech funkce (Logs).
    console.error("Stažení kurzů ČNB selhalo:", error);
    return Response.json({ error: "Kurzy ČNB se nepodařilo stáhnout." }, { status: 502 });
  }
});

// Den posledního uloženého kurzu („2026-12-01“), nebo null, když je tabulka prázdná.
async function newestRateDate(admin: SupabaseClient): Promise<string | null> {
  const { data, error } = await admin
    .from("exchange_rate")
    .select("rate_date")
    .order("rate_date", { ascending: false })
    .limit(1)
    .maybeSingle();
  if (error) throw new Error(error.message);
  return data?.rate_date ?? null;
}

// Je mezi dvěma dny (bez nich samotných) aspoň jeden pracovní den? Pak v tabulce
// chybí lístek. Svátek se tu bere jako pracovní den – roční soubor pak nic nepřidá.
function hasWorkdayBetween(from: string, to: string): boolean {
  const day = new Date(`${from}T00:00:00Z`);
  day.setUTCDate(day.getUTCDate() + 1);
  while (day.toISOString().slice(0, 10) < to) {
    const weekday = day.getUTCDay(); // 0 = neděle, 6 = sobota
    if (weekday !== 0 && weekday !== 6) return true;
    day.setUTCDate(day.getUTCDate() + 1);
  }
  return false;
}

// Stáhne textový soubor z ČNB. Chybová odpověď je výjimka.
async function download(url: string): Promise<string> {
  const response = await fetch(url);
  if (!response.ok) {
    throw new Error(`ČNB odpověděla ${response.status} pro ${url}`);
  }
  return await response.text();
}

// Denní lístek:
//   30.11.2026 #229
//   země|měna|množství|kód|kurz
//   Austrálie|dolar|1|AUD|14,807
function parseDailyFile(text: string): RateRow[] {
  const lines = text.split("\n").map((line) => line.trim()).filter((line) => line !== "");
  const date = czechDateToIso(lines[0].split(" ")[0]);
  const fetchedAt = new Date().toISOString();
  const rows: RateRow[] = [];
  // První dva řádky jsou datum a názvy sloupců.
  for (const line of lines.slice(2)) {
    const parts = line.split("|");
    if (parts.length !== 5) continue;
    rows.push({
      currency_code: parts[3],
      rate_date: date,
      rate: parts[4].replace(",", "."),
      amount: Number(parts[2]),
      source: "CNB",
      fetched_at: fetchedAt,
    });
  }
  return rows;
}

// Roční soubor:
//   Datum|1 AUD|1 BGN|...|100 JPY|...
//   02.01.2024|15,278|12,621|...|15,862|...
// Když se během roku změní seznam měn, uprostřed souboru je nový řádek „Datum|…“.
function parseYearFile(text: string): RateRow[] {
  const fetchedAt = new Date().toISOString();
  const rows: RateRow[] = [];
  // Sloupce podle posledního řádku s názvy: množství a kód měny („100 JPY“).
  let columns: { amount: number; code: string }[] = [];

  for (const rawLine of text.split("\n")) {
    const line = rawLine.trim();
    if (line === "") continue;
    const parts = line.split("|");

    if (parts[0] === "Datum") {
      columns = parts.slice(1).map((header) => {
        const [amount, code] = header.trim().split(" ");
        return { amount: Number(amount), code };
      });
      continue;
    }

    const date = czechDateToIso(parts[0]);
    parts.slice(1).forEach((value, index) => {
      const column = columns[index];
      const rate = value.trim();
      // Prázdná hodnota: kurz měny ten den nebyl vyhlášen.
      if (!column || rate === "") return;
      rows.push({
        currency_code: column.code,
        rate_date: date,
        rate: rate.replace(",", "."),
        amount: column.amount,
        source: "CNB",
        fetched_at: fetchedAt,
      });
    });
  }
  return rows;
}

// „02.01.2024“ → „2024-01-02“
function czechDateToIso(text: string): string {
  const [day, month, year] = text.split(".");
  if (!day || !month || !year) {
    throw new Error(`Neplatné datum v souboru ČNB: ${text}`);
  }
  return `${year}-${month.padStart(2, "0")}-${day.padStart(2, "0")}`;
}
