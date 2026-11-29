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

## Přechod na VPS

Složky funkcí se zkopírují do složky funkcí vlastní instalace Supabase
(`volumes/functions/`) a vlastní klíče se nastaví znovu. Funkce `delete-account`
na VPS použije starší proměnnou `SUPABASE_SERVICE_ROLE_KEY`, pokud tam
`SUPABASE_SECRET_KEYS` není.
