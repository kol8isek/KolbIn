# Serverové funkce

Každá funkce je ve složce `<název>/index.ts` (TypeScript, běží v Deno). Aplikace
je volá přes `supabase.functions.invoke("<název>")`, takže název funkce na serveru
musí přesně odpovídat názvu složky.

Tajné klíče do kódu ani do Gitu nepatří. `SUPABASE_URL` a tajný klíč
(`SUPABASE_SECRET_KEYS`) předává Supabase funkcím sama, vlastní klíče (EODHD,
Anthropic…) se nastavují v administraci jako Secrets.

| Funkce | Co dělá | Krok |
|---|---|---|
| `delete-account` | smaže účet přihlášeného uživatele i se všemi daty | 1.5 |
| `cnb-rates` | stáhne kurzy ČNB do tabulky `exchange_rate` (a doplní dny, kdy plánovač neběžel); spouští ji plánovač, ne aplikace | 3.1 |
| `prices` | poslední ceny aktiv z EODHD do `price_history` (historie jednou celá, pak jednou denně poslední týden a aktuální cena nejvýš jednou za 15 minut) | 3.2 |
| `asset-search` | hledání aktiv na burzách (EODHD) a jejich přidání do tabulky `asset` (FIGI z OpenFIGI) | 3.2 |

Denní limity na uživatele (konstanty na začátku funkcí): `prices` 300 volání,
`asset-search` 50 volání. Počítají se v tabulce `api_usage` databázovou funkcí
`count_api_request` ze souboru `supabase/sql/005_hledani_a_limity.sql` – jedním
příkazem, takže limit nepřekročí ani souběžná volání. Funkce `prices` a `asset-search`
proto potřebují, aby byl soubor 005 v databázi spuštěný.

## Nasazení na vývojový server (hostovaná Supabase)

1. V administraci Supabase otevři projekt a vlevo **Edge Functions**.
2. **Deploy a new function → Via Editor**.
3. Název funkce: přesně název složky (např. `delete-account`).
4. Obsah editoru nahraď obsahem souboru `<název>/index.ts` a klikni na **Deploy function**.
   Nasazení trvá zhruba půl minuty.
5. Ověřování přihlášení (JWT) nech zapnuté, jak je ve výchozím stavu.
   Funkce `delete-account` přihlášení ověřuje i sama.

Pozdější úpravu nasadíš na stránce funkce v editoru kódu tlačítkem **Deploy updates**. Administrace
verze kódu neuchovává, platí vždy soubor v Gitu.

Když funkce vrací chybu, důvod je na stránce funkce v záložce **Logs**.

## Kurzy ČNB (`cnb-rates`)

Funkci volá plánovač databáze (pg_cron) v pracovní dny po vyhlášení kurzů. Pozná ho
podle tajného klíče v hlavičce `apikey`; bez něj funkce odpoví 401.

1. **Nasazení:** funkci `cnb-rates` nasaď stejně jako ostatní (body 1–5 výše).
2. **Vault:** v **SQL Editoru** ulož adresu projektu a tajný klíč. Tajný klíč najdeš
   v **Project Settings → API Keys** (začíná `sb_secret_`). Oba řádky spusť jen
   v SQL Editoru, do žádného souboru v Gitu je neukládej:

   ```sql
   select vault.create_secret('https://<adresa projektu>.supabase.co', 'project_url');
   select vault.create_secret('<tajný klíč sb_secret_…>', 'secret_key');
   ```

3. **Plánovač:** v SQL Editoru spusť `supabase/sql/003_denni_kurzy_cnb.sql`.
4. **Testovací kurzy pryč:** `delete from public.exchange_rate where source = 'test';`
5. **Historie od roku 2020:** jednorázově z Terminálu na Macu. Příkaz si vyžádá tajný
   klíč (při psaní se nezobrazuje a do historie příkazů se neuloží) a vypíše odpověď
   funkce. Trvá do minuty:

   ```bash
   read -s "KEY?Tajný klíč: " && echo && curl -s -X POST "https://<adresa projektu>.supabase.co/functions/v1/cnb-rates" -H "apikey: $KEY" -H "Content-Type: application/json" -d '{"from_year": 2020}'; unset KEY
   ```

   Správná odpověď vypadá jako `{"saved":54000,"from":"2020-01-02","to":"…"}`.
   (Volání přes pg_net se na dlouhé stahování nehodí: odpověď se nemusí uložit.)

6. **Kontrola** v SQL Editoru (každý dotaz zvlášť, Editor ukazuje jen výsledek posledního):

   ```sql
   select count(*), min(rate_date), max(rate_date) from public.exchange_rate;
   select status_code, content, created from net._http_response order by created desc limit 3;
   ```

Naplánované úlohy jsou vidět v **Integrations → Cron** (úloha `kurzy-cnb`).

## Ceny a hledání (`prices`, `asset-search`)

1. **Klíč EODHD:** zaregistruj se na eodhd.com a zkopíruj si **API token**. Bezplatný
   tarif má 20 dotazů denně (na vývoj stačí), ostrý provoz počítá s tarifem
   EOD + Intraday. Klíč `demo` funguje jen pro pár titulů (AAPL.US, TSLA.US,
   BTC-USD.CC) a hledání s ním nejde.
2. **Tajná proměnná:** v administraci **Edge Functions → Secrets** přidej
   `EODHD_API_KEY` s tokenem. Nepovinně `OPENFIGI_API_KEY` (bez něj platí nižší limit
   OpenFIGI, na vývoj stačí).
3. **Nasazení:** funkce `prices` a `asset-search` nasaď stejně jako ostatní (body 1–5
   v části Nasazení). Ověřování přihlášení (JWT) nech zapnuté – volá je aplikace.
4. **SQL:** v SQL Editoru spusť `supabase/sql/004_aktiva_jen_ze_serveru.sql`.
5. **Testovací ceny:** funkce `prices` je u každého aktiva nahradí skutečnými, jakmile
   pro něj stáhne historii. Zbytek se dá smazat:
   `delete from public.price_history where source = 'test';`

Když funkce vrací chybu, důvod je v záložce **Logs** (např. `EODHD historie CEZ.PR: 403`
znamená, že klíč daný titul nepokrývá).

## Hledání bez diakritiky a limity (SQL 005)

Soubor `supabase/sql/005_hledani_a_limity.sql` přidá dvě databázové funkce:
`search_assets` (hledání v aplikaci – „cez“ najde „ČEZ“, přesný ticker je nahoře)
a `count_api_request` (denní limity funkcí `prices` a `asset-search`). Pořadí je důležité:

1. **SQL:** v SQL Editoru spusť `supabase/sql/005_hledani_a_limity.sql`.
2. **Funkce:** teprve potom nasaď nové verze `prices`, `asset-search` a `cnb-rates`
   (na stránce funkce **Deploy updates**). Bez souboru 005 by `prices`
   a `asset-search` odpovídaly chybou 500 (v Logs `Započítání dotazu: …`).
3. **Kontrola** v SQL Editoru (každý dotaz zvlášť):

   ```sql
   select symbol, name from public.search_assets('cez a');
   select symbol, name from public.search_assets('aapl');
   ```

   První dotaz najde „ČEZ a.s.“ podle názvu bez diakritiky, druhý vrátí Apple jako
   první řádek.

## Přechod na VPS

Složky funkcí se zkopírují do složky funkcí vlastní instalace Supabase
(`volumes/functions/`) a vlastní klíče se nastaví znovu. Funkce `delete-account`
na VPS použije starší proměnnou `SUPABASE_SERVICE_ROLE_KEY`, pokud tam
`SUPABASE_SECRET_KEYS` není. Stejně tak `cnb-rates`: do Vaultu se na VPS uloží adresa
vlastní instalace a její `service_role` klíč, pak se spustí `003` a jednorázové
stažení historie. Pro `prices` a `asset-search` se znovu nastaví `EODHD_API_KEY`
(a případně `OPENFIGI_API_KEY`).
