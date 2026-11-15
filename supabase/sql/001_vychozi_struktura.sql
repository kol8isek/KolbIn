-- =====================================================================
-- KOLBIN - databáze pro Supabase (PostgreSQL)
-- Odpovídá dokumentu Struktura_databaze.txt, verze 2.2 (19 tabulek).
--
-- Spouští se v SQL Editoru administrace Supabase (Studio) na serveru.
-- Skript je opakovatelný: existující objekty přeskočí nebo nahradí
-- a data v tabulkách nemaže. Běží v jedné transakci - buď projde celý,
-- nebo se neprovede nic.
--
-- Data uživatele chrání pravidla RLS (každý vidí jen svoje řádky).
-- Společnou mezipaměť tržních dat plní jen serverové funkce pod tajným
-- servisním klíčem, na který se RLS nevztahuje; uživatelé ji jen čtou.
-- =====================================================================

begin;

-- ---------------------------------------------------------------------
-- 1) Výčtové typy
-- ---------------------------------------------------------------------
do $$
begin
  if to_regtype('public.asset_type') is null then
    create type public.asset_type as enum ('stock', 'etf', 'crypto', 'fund');
  end if;
  if to_regtype('public.tx_type') is null then
    create type public.tx_type as enum ('buy', 'sell', 'dividend', 'fee');
  end if;
  if to_regtype('public.tx_source') is null then
    create type public.tx_source as enum ('manual', 'import', 'api');
  end if;
  if to_regtype('public.alert_direction') is null then
    create type public.alert_direction as enum ('above', 'below');
  end if;
  if to_regtype('public.import_target_field') is null then
    create type public.import_target_field as enum ('trade_date', 'isin', 'symbol', 'tx_type',
      'quantity', 'price_per_unit', 'fee', 'currency', 'id_external', 'note');
  end if;
  if to_regtype('public.api_service') is null then
    create type public.api_service as enum ('prices', 'intraday', 'news', 'ai', 'figi');
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 2) Data uživatelů a číselníky
-- ---------------------------------------------------------------------

-- 1. profile - doplňující údaje k účtu, klíč je shodný s auth.users.id
create table if not exists public.profile (
  id             uuid primary key references auth.users (id) on delete cascade,
  display_name   varchar(80),
  base_currency  char(3) not null default 'CZK',
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

-- 2. broker - číselník brokerů, plní ho autor
create table if not exists public.broker (
  id_broker      smallint generated always as identity primary key,
  name           varchar(60) not null unique,
  api_supported  boolean not null default false
);

-- 3. asset - společný seznam aktiv
create table if not exists public.asset (
  id_asset    bigint generated always as identity primary key,
  isin        char(12) unique,
  symbol      varchar(20) not null,
  name        varchar(120) not null,
  asset_type  public.asset_type not null,
  currency    char(3) not null,
  exchange    varchar(20),
  figi        char(12) unique,
  created_at  timestamptz not null default now(),
  constraint asset_symbol_exchange_key unique (symbol, exchange),
  -- kryptoměny nemají ISIN, fondy nemusí mít burzu; jedno z toho ale být musí
  constraint asset_isin_or_exchange check (isin is not null or exchange is not null)
);

-- 4. portfolio - účet u brokera
create table if not exists public.portfolio (
  id_portfolio   bigint generated always as identity primary key,
  user_id        uuid not null default auth.uid() references public.profile (id) on delete cascade,
  id_broker      smallint references public.broker (id_broker) on delete set null,
  name           varchar(80) not null,
  base_currency  char(3) not null default 'CZK',
  sort_order     int not null default 0,
  created_at     timestamptz not null default now(),
  note           varchar(255),
  constraint portfolio_user_name_key unique (user_id, name)
);

-- 5. transaction - nákupy, prodeje, dividendy a poplatky
--    (vlastníka určuje portfolio, kurz ČNB se dohledává v exchange_rate)
create table if not exists public.transaction (
  id_transaction  bigint generated always as identity primary key,
  id_portfolio    bigint not null references public.portfolio (id_portfolio) on delete cascade,
  id_asset        bigint not null references public.asset (id_asset) on delete restrict,
  tx_type         public.tx_type not null,
  quantity        numeric(24,8) not null,
  price_per_unit  numeric(18,8) not null,
  fee             numeric(18,6) not null default 0,
  currency        char(3) not null,
  trade_date      date not null,
  id_external     varchar(64),
  source          public.tx_source not null default 'manual',
  imported_at     timestamptz,
  note            varchar(255),
  created_at      timestamptz not null default now(),
  -- opakovaný import téhož výpisu nevytvoří transakce dvakrát
  constraint transaction_portfolio_external_key unique (id_portfolio, id_external),
  constraint transaction_non_negative check (quantity >= 0 and price_per_unit >= 0 and fee >= 0)
);
create index if not exists transaction_id_asset_idx on public.transaction (id_asset);
create index if not exists transaction_trade_date_idx on public.transaction (trade_date);

-- 6. watchlist - seznamy sledovaných aktiv
create table if not exists public.watchlist (
  id_watchlist  bigint generated always as identity primary key,
  user_id       uuid not null default auth.uid() references public.profile (id) on delete cascade,
  name          varchar(80) not null,
  sort_order    int not null default 0,
  created_at    timestamptz not null default now(),
  constraint watchlist_user_name_key unique (user_id, name)
);

-- 7. watchlist_item - vazební tabulka mezi watchlisty a aktivy
create table if not exists public.watchlist_item (
  id_watchlist  bigint not null references public.watchlist (id_watchlist) on delete cascade,
  id_asset      bigint not null references public.asset (id_asset) on delete restrict,
  sort_order    int not null default 0,
  added_at      timestamptz not null default now(),
  primary key (id_watchlist, id_asset)
);
create index if not exists watchlist_item_id_asset_idx on public.watchlist_item (id_asset);

-- 8. price_alert - cenová upozornění
create table if not exists public.price_alert (
  id_price_alert  bigint generated always as identity primary key,
  user_id         uuid not null default auth.uid() references public.profile (id) on delete cascade,
  id_asset        bigint not null references public.asset (id_asset) on delete restrict,
  target_price    numeric(18,8) not null check (target_price > 0),
  currency        char(3) not null,
  direction       public.alert_direction not null,
  is_active       boolean not null default true,
  created_at      timestamptz not null default now(),
  triggered_at    timestamptz
);
create index if not exists price_alert_user_id_idx on public.price_alert (user_id);
create index if not exists price_alert_active_idx on public.price_alert (id_asset) where is_active;

-- 9. import_profile - nastavení importu výpisu
create table if not exists public.import_profile (
  id_import_profile  bigint generated always as identity primary key,
  user_id            uuid not null default auth.uid() references public.profile (id) on delete cascade,
  name               varchar(80) not null,
  id_broker          smallint references public.broker (id_broker) on delete set null,
  delimiter_char     char(1) not null default ';',
  file_encoding      varchar(20) not null default 'UTF-8',
  date_format        varchar(30) not null,
  decimal_separator  char(1) not null default ',' check (decimal_separator in (',', '.')),
  created_at         timestamptz not null default now(),
  last_used_at       timestamptz,
  constraint import_profile_user_name_key unique (user_id, name)
);

-- 10. import_column_map - který sloupec výpisu je které pole transakce
create table if not exists public.import_column_map (
  id_import_profile  bigint not null references public.import_profile (id_import_profile) on delete cascade,
  target_field       public.import_target_field not null,
  source_column      varchar(80) not null,
  primary key (id_import_profile, target_field)
);

-- 11. import_type_map - převod názvů operací na typy transakcí
create table if not exists public.import_type_map (
  id_import_profile  bigint not null references public.import_profile (id_import_profile) on delete cascade,
  source_value       varchar(80) not null,
  tx_type            public.tx_type not null,
  primary key (id_import_profile, source_value)
);

-- 12. broker_connection - propojení portfolia s rozhraním brokera (nejvýše jedno)
create table if not exists public.broker_connection (
  id_broker_connection  bigint generated always as identity primary key,
  id_portfolio          bigint not null unique references public.portfolio (id_portfolio) on delete cascade,
  account_label         varchar(80) not null,
  is_active             boolean not null default true,
  last_sync_at          timestamptz,
  reported_value        numeric(18,2),
  reported_at           timestamptz,
  created_at            timestamptz not null default now()
);

-- 13. api_usage - počet dotazů uživatele na server za den (zapisuje jen server)
create table if not exists public.api_usage (
  user_id        uuid not null references public.profile (id) on delete cascade,
  usage_date     date not null default current_date,
  service        public.api_service not null,
  request_count  int not null default 0 check (request_count >= 0),
  primary key (user_id, usage_date, service)
);

-- ---------------------------------------------------------------------
-- 3) Společná mezipaměť tržních dat (plní jen server)
-- ---------------------------------------------------------------------

-- 14. price_history - denní ceny, jedna cena aktiva za den
create table if not exists public.price_history (
  id           bigint generated always as identity primary key,
  id_asset     bigint not null references public.asset (id_asset) on delete cascade,
  price_date   date not null,
  close_price  numeric(18,8) not null,
  source       varchar(20) not null default 'eodhd',
  fetched_at   timestamptz not null default now(),
  constraint price_history_asset_date_key unique (id_asset, price_date)
);

-- 15. price_intraday - ceny v průběhu posledního obchodního dne (graf 1D)
create table if not exists public.price_intraday (
  id_asset    bigint not null references public.asset (id_asset) on delete cascade,
  price_time  timestamptz not null,
  price       numeric(18,8) not null,
  fetched_at  timestamptz not null default now(),
  primary key (id_asset, price_time)
);

-- 16. exchange_rate - kurzovní lístek ČNB (CZK = částka * rate / amount)
create table if not exists public.exchange_rate (
  id             bigint generated always as identity primary key,
  currency_code  char(3) not null,
  rate_date      date not null,
  rate           numeric(14,6) not null check (rate > 0),
  amount         smallint not null default 1 check (amount > 0),
  source         varchar(20) not null default 'CNB',
  fetched_at     timestamptz not null default now(),
  constraint exchange_rate_currency_date_key unique (currency_code, rate_date)
);

-- 17. news_item - zprávy k firmám
create table if not exists public.news_item (
  id            bigint generated always as identity primary key,
  title         varchar(255) not null,
  source        varchar(80) not null,
  url           varchar(500) not null,
  url_hash      char(64) not null unique,
  published_at  timestamptz not null,
  fetched_at    timestamptz not null default now()
);
create index if not exists news_item_published_at_idx on public.news_item (published_at desc);

-- 18. news_item_asset - vazební tabulka mezi zprávami a aktivy
create table if not exists public.news_item_asset (
  id_news_item  bigint not null references public.news_item (id) on delete cascade,
  id_asset      bigint not null references public.asset (id_asset) on delete cascade,
  primary key (id_news_item, id_asset)
);
create index if not exists news_item_asset_id_asset_idx on public.news_item_asset (id_asset);

-- 19. ai_summary - shrnutí zprávy umělou inteligencí, jedno na zprávu
create table if not exists public.ai_summary (
  id             bigint generated always as identity primary key,
  id_news_item   bigint not null unique references public.news_item (id) on delete cascade,
  summary_text   text not null,
  model          varchar(60) not null,
  input_tokens   int not null check (input_tokens >= 0),
  output_tokens  int not null check (output_tokens >= 0),
  generated_at   timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 4) Automatické akce
-- ---------------------------------------------------------------------

-- Po registraci vznikne profil (jméno se vezme z údajů zadaných při registraci).
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profile (id, display_name)
  values (new.id, left(nullif(new.raw_user_meta_data ->> 'display_name', ''), 80))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Při úpravě profilu se aktualizuje updated_at.
create or replace function public.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists profile_set_updated_at on public.profile;
create trigger profile_set_updated_at
  before update on public.profile
  for each row execute function public.set_updated_at();

-- ---------------------------------------------------------------------
-- 5) Zabezpečení přístupu k řádkům (RLS)
-- ---------------------------------------------------------------------
alter table public.profile           enable row level security;
alter table public.broker            enable row level security;
alter table public.asset             enable row level security;
alter table public.portfolio         enable row level security;
alter table public.transaction       enable row level security;
alter table public.watchlist         enable row level security;
alter table public.watchlist_item    enable row level security;
alter table public.price_alert       enable row level security;
alter table public.import_profile    enable row level security;
alter table public.import_column_map enable row level security;
alter table public.import_type_map   enable row level security;
alter table public.broker_connection enable row level security;
alter table public.api_usage         enable row level security;
alter table public.price_history     enable row level security;
alter table public.price_intraday    enable row level security;
alter table public.exchange_rate     enable row level security;
alter table public.news_item         enable row level security;
alter table public.news_item_asset   enable row level security;
alter table public.ai_summary        enable row level security;

-- a) profil: uživatel čte a upravuje jen svůj (vzniká triggerem, maže se se smazáním účtu)
drop policy if exists vlastni_profil_cteni on public.profile;
create policy vlastni_profil_cteni on public.profile
  for select to authenticated
  using (id = (select auth.uid()));

drop policy if exists vlastni_profil_uprava on public.profile;
create policy vlastni_profil_uprava on public.profile
  for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

-- b) tabulky se sloupcem user_id: řádek patří přihlášenému uživateli
drop policy if exists vlastni_portfolia on public.portfolio;
create policy vlastni_portfolia on public.portfolio
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists vlastni_watchlisty on public.watchlist;
create policy vlastni_watchlisty on public.watchlist
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists vlastni_upozorneni on public.price_alert;
create policy vlastni_upozorneni on public.price_alert
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

drop policy if exists vlastni_profily_importu on public.import_profile;
create policy vlastni_profily_importu on public.import_profile
  for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- c) podřízené tabulky bez user_id: vlastník se ověří přes nadřazený záznam
drop policy if exists vlastni_transakce on public.transaction;
create policy vlastni_transakce on public.transaction
  for all to authenticated
  using (exists (
    select 1 from public.portfolio p
    where p.id_portfolio = transaction.id_portfolio
      and p.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.portfolio p
    where p.id_portfolio = transaction.id_portfolio
      and p.user_id = (select auth.uid())));

drop policy if exists vlastni_propojeni on public.broker_connection;
create policy vlastni_propojeni on public.broker_connection
  for all to authenticated
  using (exists (
    select 1 from public.portfolio p
    where p.id_portfolio = broker_connection.id_portfolio
      and p.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.portfolio p
    where p.id_portfolio = broker_connection.id_portfolio
      and p.user_id = (select auth.uid())));

drop policy if exists vlastni_polozky_watchlistu on public.watchlist_item;
create policy vlastni_polozky_watchlistu on public.watchlist_item
  for all to authenticated
  using (exists (
    select 1 from public.watchlist w
    where w.id_watchlist = watchlist_item.id_watchlist
      and w.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.watchlist w
    where w.id_watchlist = watchlist_item.id_watchlist
      and w.user_id = (select auth.uid())));

drop policy if exists vlastni_mapovani_sloupcu on public.import_column_map;
create policy vlastni_mapovani_sloupcu on public.import_column_map
  for all to authenticated
  using (exists (
    select 1 from public.import_profile ip
    where ip.id_import_profile = import_column_map.id_import_profile
      and ip.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.import_profile ip
    where ip.id_import_profile = import_column_map.id_import_profile
      and ip.user_id = (select auth.uid())));

drop policy if exists vlastni_mapovani_typu on public.import_type_map;
create policy vlastni_mapovani_typu on public.import_type_map
  for all to authenticated
  using (exists (
    select 1 from public.import_profile ip
    where ip.id_import_profile = import_type_map.id_import_profile
      and ip.user_id = (select auth.uid())))
  with check (exists (
    select 1 from public.import_profile ip
    where ip.id_import_profile = import_type_map.id_import_profile
      and ip.user_id = (select auth.uid())));

-- d) api_usage: uživatel smí svoje řádky jen číst, zapisuje server
drop policy if exists vlastni_vyuziti_cteni on public.api_usage;
create policy vlastni_vyuziti_cteni on public.api_usage
  for select to authenticated
  using (user_id = (select auth.uid()));

-- e) číselníky: broker jen ke čtení, aktiva ke čtení a přidávání
drop policy if exists brokeri_cteni on public.broker;
create policy brokeri_cteni on public.broker
  for select to authenticated
  using (true);

drop policy if exists aktiva_cteni on public.asset;
create policy aktiva_cteni on public.asset
  for select to authenticated
  using (true);

drop policy if exists aktiva_pridani on public.asset;
create policy aktiva_pridani on public.asset
  for insert to authenticated
  with check (true);

-- f) společná mezipaměť: přihlášení uživatelé jen čtou
drop policy if exists ceny_cteni on public.price_history;
create policy ceny_cteni on public.price_history
  for select to authenticated using (true);

drop policy if exists ceny_dne_cteni on public.price_intraday;
create policy ceny_dne_cteni on public.price_intraday
  for select to authenticated using (true);

drop policy if exists kurzy_cteni on public.exchange_rate;
create policy kurzy_cteni on public.exchange_rate
  for select to authenticated using (true);

drop policy if exists zpravy_cteni on public.news_item;
create policy zpravy_cteni on public.news_item
  for select to authenticated using (true);

drop policy if exists zpravy_aktiva_cteni on public.news_item_asset;
create policy zpravy_aktiva_cteni on public.news_item_asset
  for select to authenticated using (true);

drop policy if exists shrnuti_cteni on public.ai_summary;
create policy shrnuti_cteni on public.ai_summary
  for select to authenticated using (true);

-- Nepřihlášený uživatel (role anon) nemá k tabulkám přístup vůbec,
-- přihlášenému povolují konkrétní řádky až pravidla výše.
revoke all on all tables in schema public from anon;
grant select, insert, update, delete on all tables in schema public to authenticated;
grant usage, select on all sequences in schema public to authenticated;

-- ---------------------------------------------------------------------
-- 6) Výchozí data číselníku brokerů
-- ---------------------------------------------------------------------
insert into public.broker (name, api_supported) values
  ('XTB', false),
  ('Trading 212', true),
  ('Fio e-Broker', false),
  ('Interactive Brokers', false),
  ('Revolut', false),
  ('Coinbase', false)
on conflict (name) do nothing;

commit;

-- ---------------------------------------------------------------------
-- Poznámky k provozu
-- ---------------------------------------------------------------------
-- * Serverové funkce zapisují do mezipaměti a do api_usage pod servisním
--   klíčem (service_role), který RLS obchází. Ten klíč nesmí být v aplikaci.
-- * Smazání účtu provede serverová funkce přes správu účtů Supabase
--   (smazání v auth.users); navázaná data zmizí díky ON DELETE CASCADE.
-- * Plánované úlohy (stahování cen a kurzů ČNB) se nastaví až se serverovými
--   funkcemi, nejsou součástí tohoto skriptu.
