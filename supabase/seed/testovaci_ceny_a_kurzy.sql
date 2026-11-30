-- Testovací ceny a kurzy pro vývojový server (krok 2.4). Na ostrý server se nespouští.
--
-- Skutečné kurzy ČNB doplní serverová funkce cnb-rates (krok 3.1) a ceny funkce
-- prices (krok 3.2). Testovací řádky mají source = 'test', aby šly poznat a smazat.
-- Čísla jsou vymyšlená, jen přibližně odpovídají skutečnosti.
--
-- Skript jde spustit opakovaně: řádek, který už v tabulce je (stejná měna a den,
-- nebo stejné aktivum a den), se přeskočí. Nejdřív musí být spuštěný
-- testovaci_aktiva.sql.

-- Kurzy USD, EUR a GBP za každý pracovní den od 1. 1. 2020 do dneška.
-- O víkendech kurz chybí stejně jako u ČNB, takže se dá vyzkoušet „poslední předchozí kurz“.
insert into public.exchange_rate (currency_code, rate_date, rate, amount, source)
select z.code,
       d::date,
       round((z.base + z.swing * sin(((d::date - date '2020-01-01') / z.period)::float8))::numeric, 3),
       1,
       'test'
from (values ('USD', 22.5, 1.2, 45.0),
             ('EUR', 25.0, 0.6, 60.0),
             ('GBP', 29.0, 0.8, 50.0)) as z(code, base, swing, period)
cross join generate_series(date '2020-01-01', current_date, interval '1 day') as d
where extract(isodow from d) < 6
on conflict (currency_code, rate_date) do nothing;

-- Ceny testovacích aktiv za posledních 30 dní, mírně stoupající ke dnešní ceně (base).
-- Akcie a ETF jen v pracovní dny, kryptoměny každý den.
insert into public.price_history (id_asset, price_date, close_price, source)
select a.id_asset,
       d::date,
       round((z.base * (0.94 + 0.06 * (d::date - (current_date - 30)) / 30.0
                        + 0.01 * sin(((d::date - date '2020-01-01') / 2.0)::float8)))::numeric, 4),
       'test'
from (values ('AAPL',    'US',    240.0),
             ('MSFT',    'US',    480.0),
             ('NVDA',    'US',    180.0),
             ('AMZN',    'US',    230.0),
             ('TSLA',    'US',    400.0),
             ('GOOGL',   'US',    280.0),
             ('AMAT',    'US',    200.0),
             ('CEZ',     'PR',   1100.0),
             ('KOMB',    'PR',    900.0),
             ('EUNL',    'XETRA', 105.0),
             ('SXR8',    'XETRA', 600.0),
             ('VUSA',    'XETRA', 110.0),
             ('VWCE',    'XETRA', 140.0),
             ('BTC-USD', 'CC',  95000.0),
             ('ETH-USD', 'CC',   3500.0)) as z(symbol, exchange, base)
join public.asset a on a.symbol = z.symbol and a.exchange = z.exchange
cross join generate_series(current_date - 30, current_date, interval '1 day') as d
where a.asset_type = 'crypto' or extract(isodow from d) < 6
on conflict (id_asset, price_date) do nothing;

-- Smazání testovacích cen a kurzů (před kroky 3.1 a 3.2, aby nezůstaly mezi skutečnými):
--   delete from public.exchange_rate where source = 'test';
--   delete from public.price_history where source = 'test';
