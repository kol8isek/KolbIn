-- 006: ceny během dne pro graf 1D (krok 4.3).
--
-- Rozhraní EODHD pro průběh dne (intraday) má data až několik hodin po skončení
-- obchodování, u kryptoměn se zpožděním i 8 hodin. Dnešní průběh si proto server
-- skládá sám: plánovač každých 15 minut zavolá serverovou funkci intraday a ta uloží
-- aktuální cenu (zpožděnou asi o 15 minut) každého aktiva, které si někdo za poslední
-- týden otevřel v grafu 1D. Ceny jsou v tabulce price_intraday ze souboru 001.
--
-- Soubor přidá:
--   1) sloupec asset.intraday_requested_at – kdy si aktivum naposledy někdo otevřel v 1D,
--   2) databázovou funkci intraday_collect_list – seznam aktiv pro plánovač,
--   3) dvě naplánované úlohy: ukládání cen každých 15 minut a denní úklid.
--
-- Plánovač potřebuje ve Vaultu adresu projektu a tajný klíč (project_url, secret_key),
-- stejně jako úloha kurzy-cnb ze souboru 003. Na ostrém serveru se spouští po 005.
-- Skript jde spustit opakovaně: sloupec se přidá jen jednou, funkce a úlohy se přepíšou.

-- ---------------------------------------------------------------------
-- 1) Kdy si aktivum naposledy někdo otevřel v grafu 1D
-- ---------------------------------------------------------------------

-- Zapisuje jen serverová funkce intraday (tajným klíčem). Uživatelé sloupec jen čtou
-- jako ostatní sloupce aktiva – měnit aktiva jim pravidla RLS nedovolí.
alter table public.asset add column if not exists intraday_requested_at timestamptz;

comment on column public.asset.intraday_requested_at is
  'Kdy si aktivum naposledy někdo otevřel v grafu 1D. Plánovač ukládá ceny během dne jen aktivům otevřeným za poslední týden.';

-- ---------------------------------------------------------------------
-- 2) Seznam aktiv pro plánovač
-- ---------------------------------------------------------------------

-- Aktiva otevřená v 1D za poslední týden a k nim první a poslední uložený okamžik
-- v price_intraday (v tabulce je jen poslední obchodní den, takže první okamžik je
-- začátek obchodování). Aktivum bez uložených cen má oba časy null.
-- Jeden dotaz místo načítání všech cen: funkce intraday potřebuje jen tyhle dva časy.
-- left join = aktivum je ve výsledku, i když ještě žádnou cenu nemá.
create or replace function public.intraday_collect_list()
returns table (id_asset bigint, symbol text, exchange text, asset_type text,
               first_time timestamptz, last_time timestamptz)
language sql
stable
security invoker
set search_path = ''
as $$
  select a.id_asset, a.symbol::text, a.exchange::text, a.asset_type::text,
         min(p.price_time), max(p.price_time)
  from public.asset as a
  left join public.price_intraday as p on p.id_asset = a.id_asset
  where a.intraday_requested_at > now() - interval '7 days'
  group by a.id_asset;
$$;

-- Volá ji jen serverová funkce tajným klíčem (role service_role).
revoke execute on function public.intraday_collect_list() from public, anon, authenticated;
grant execute on function public.intraday_collect_list() to service_role;

-- ---------------------------------------------------------------------
-- 3) Plánovač
-- ---------------------------------------------------------------------

-- Rozšíření pg_cron a pg_net už zapnul soubor 003; pro jistotu ještě jednou.
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;

-- Každých 15 minut (0, 15, 30 a 45 minut každé hodiny) uložit aktuální ceny.
-- Funkce pozná plánovač podle tajného klíče v hlavičce apikey a podle {"collect": true}.
select cron.schedule(
  'ceny-behem-dne',
  '*/15 * * * *',
  $$
  select net.http_post(
    url := (select decrypted_secret from vault.decrypted_secrets where name = 'project_url')
           || '/functions/v1/intraday',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'apikey', (select decrypted_secret from vault.decrypted_secrets where name = 'secret_key')
    ),
    body := '{"collect": true}'::jsonb,
    timeout_milliseconds := 60000
  ) as request_id;
  $$
);

-- Každý den ve 3:30 UTC smazat ceny aktiv, která si nikdo týden neotevřel v 1D
-- (plánovač je už neobnovuje). Tabulka tak drží jen aktiva, o která někdo stojí.
-- delete … using: smaže řádky price_intraday, ke kterým aktivum splňuje podmínku.
select cron.schedule(
  'ceny-behem-dne-uklid',
  '30 3 * * *',
  $$
  delete from public.price_intraday as p
  using public.asset as a
  where a.id_asset = p.id_asset
    and (a.intraday_requested_at is null
         or a.intraday_requested_at < now() - interval '7 days');
  $$
);
