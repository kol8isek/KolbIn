-- 003: denní stažení kurzů ČNB (krok 3.1).
--
-- Plánovač pg_cron v pracovní dny zavolá serverovou funkci cnb-rates (přes pg_net),
-- která stáhne kurzovní lístek do tabulky exchange_rate. ČNB vyhlašuje kurzy kolem
-- 14:30 našeho času; pg_cron počítá v UTC, takže 14:00 UTC je 15:00 v zimě a 16:00
-- v létě.
--
-- Adresa projektu a tajný klíč v tomto souboru nejsou. Před spuštěním je potřeba je
-- uložit do Vaultu pod názvy project_url a secret_key (postup je v
-- supabase/functions/README.md). Na VPS se uloží adresa a klíč vlastní instalace.
--
-- Skript jde spustit opakovaně: naplánovaná úloha se stejným názvem se jen přepíše.

-- Rozšíření: pg_cron (plánovač) a pg_net (volání adres z databáze).
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

select cron.schedule(
  'kurzy-cnb',              -- název úlohy
  '0 14 * * 1-5',           -- v 14:00 UTC, pondělí až pátek
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
           || '/functions/v1/cnb-rates',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', (select decrypted_secret from vault.decrypted_secrets where name = 'secret_key')
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  ) as request_id;
  $$
);
