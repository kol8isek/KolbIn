-- 005: hledání aktiv bez diakritiky a spolehlivé denní limity.
--
-- 1) search_assets – hledání v číselníku aktiv pro aplikaci:
--    - nerozlišuje diakritiku ani velká a malá písmena („cez“ najde „ČEZ“),
--    - přesná shoda tickeru nebo ISINu je vždy nahoře. Dřív se výsledky řadily podle
--      názvu a uřízly po 50, takže při mnoha shodách v názvech mohl přesný ticker
--      vypadnout (třeba krátký ticker mezi desítkami názvů, které ho obsahují).
-- 2) count_api_request – započítání dotazu do denního limitu jedním příkazem.
--    Serverové funkce dřív počet přečetly a pak zapsaly o jedna vyšší; dva souběžné
--    dotazy tak mohly přečíst stejný počet a limit překročit.
--
-- Skript jde spustit opakovaně a na ostrém serveru se spouští po 004.

-- Rozšíření unaccent odstraní z textu diakritiku: unaccent('Čez') = 'Cez'.
create extension if not exists unaccent with schema extensions;

-- ---------------------------------------------------------------------
-- 1) Hledání aktiv
-- ---------------------------------------------------------------------

-- Volá ji aplikace: supabase.rpc("search_assets", params: ["p_query": text]).
-- security invoker = běží s právy přihlášeného uživatele, takže platí pravidla RLS.
-- stable = jen čte, při stejných datech vrací stejný výsledek.
-- search_path = '' a plné názvy (public.…, extensions.…): funkci nejde podstrčit
-- jinou tabulku nebo funkci se stejným jménem.
create or replace function public.search_assets(p_query text)
returns setof public.asset
language sql
stable
security invoker
set search_path = ''
as $$
  with q as (
    -- plain: hledaný text malými písmeny bez diakritiky.
    -- pattern: totéž pro LIKE, kde % a _ znamenají „cokoli“ a „jeden znak“;
    -- zpětné lomítko před nimi z nich udělá obyčejné znaky.
    select plain,
           replace(replace(replace(plain, '\', '\\'), '%', '\%'), '_', '\_') as pattern
    from (
      -- unaccent se dvěma parametry: slovník se jménem schématu, jinak by ho
      -- funkce s prázdným search_path nenašla.
      select lower(extensions.unaccent('extensions.unaccent'::regdictionary, trim(p_query))) as plain
    ) as input
  )
  select a.*
  from public.asset as a, q
  where q.plain <> ''
    and (lower(extensions.unaccent('extensions.unaccent'::regdictionary, a.name)) like '%' || q.pattern || '%'
         or lower(a.symbol) like q.pattern || '%'
         or lower(a.isin) like q.pattern || '%')
  order by
    -- Nejdřív přesný ticker nebo ISIN, pak ticker začínající textem, pak název
    -- začínající textem, nakonec ostatní; ve skupině podle názvu.
    case
      when lower(a.symbol) = q.plain or lower(a.isin) = q.plain then 0
      when lower(a.symbol) like q.pattern || '%' then 1
      when lower(extensions.unaccent('extensions.unaccent'::regdictionary, a.name)) like q.pattern || '%' then 2
      else 3
    end,
    a.name
  limit 50;
$$;

-- Hledat smí jen přihlášený uživatel (aktiva čtou i tak jen přihlášení, viz RLS).
revoke execute on function public.search_assets(text) from public, anon;
grant execute on function public.search_assets(text) to authenticated;

-- ---------------------------------------------------------------------
-- 2) Denní limity serverových funkcí
-- ---------------------------------------------------------------------

-- Započítá jeden dotaz uživatele na službu (prices, search…) do dnešního počtu
-- a vrátí true. Když je dnešní limit vyčerpaný, nic nezapíše a vrátí false.
-- Den se počítá v UTC stejně jako ve funkcích.
--
-- insert … on conflict do update: první dotaz dne vloží řádek s počtem 1, další
-- zvýší počet o jedna – ale jen dokud je menší než limit (where). existing je řádek,
-- který už v tabulce je. Databáze to provede jako jeden příkaz, takže ani souběžné
-- dotazy limit nepřekročí. returning vrátí řádek jen tehdy, když se opravdu vložil
-- nebo zvýšil.
create or replace function public.count_api_request(p_user_id uuid, p_service public.api_service, p_limit int)
returns boolean
language sql
security invoker
set search_path = ''
as $$
  with counted as (
    insert into public.api_usage as existing (user_id, usage_date, service, request_count)
    values (p_user_id, (now() at time zone 'utc')::date, p_service, 1)
    on conflict (user_id, usage_date, service)
    do update set request_count = existing.request_count + 1
      where existing.request_count < p_limit
    returning 1
  )
  select exists (select 1 from counted);
$$;

-- Volají ji jen serverové funkce tajným klíčem (role service_role). Uživatel by si
-- jinak mohl počty měnit sám.
revoke execute on function public.count_api_request(uuid, public.api_service, int) from public, anon, authenticated;
grant execute on function public.count_api_request(uuid, public.api_service, int) to service_role;
