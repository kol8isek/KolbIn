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
| `cnb-rates` | stáhne kurzy ČNB do tabulky `exchange_rate`; spouští ji plánovač, ne aplikace | 3.1 |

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

## Přechod na VPS

Složky funkcí se zkopírují do složky funkcí vlastní instalace Supabase
(`volumes/functions/`) a vlastní klíče se nastaví znovu. Funkce `delete-account`
na VPS použije starší proměnnou `SUPABASE_SERVICE_ROLE_KEY`, pokud tam
`SUPABASE_SECRET_KEYS` není. Stejně tak `cnb-rates`: do Vaultu se na VPS uloží adresa
vlastní instalace a její `service_role` klíč, pak se spustí `003` a jednorázové
stažení historie.
