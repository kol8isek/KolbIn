-- Testovací aktiva pro vývojový server (krok 2.2). Na ostrý server se nespouští:
-- tam nová aktiva vkládá jen serverová funkce asset-search (krok 3.2).
--
-- Burzy jsou zapsané kódy rozhraní EODHD, aby šly v kroku 3.2 rovnou použít
-- pro ceny (např. AAPL.US, CEZ.PR, EUNL.XETRA, BTC-USD.CC):
--   US = americké burzy, PR = Praha, XETRA = Frankfurt, CC = kryptoměny.
-- Kryptoměny nemají ISIN, poznají se podle symbolu a burzy.
--
-- Skript jde spustit opakovaně: aktivum, které už v tabulce je (stejný ISIN,
-- nebo stejný symbol a burza), se přeskočí.

insert into public.asset (symbol, name, isin, asset_type, currency, exchange) values
  -- akcie z USA
  ('AAPL',    'Apple Inc.',                                  'US0378331005', 'stock',  'USD', 'US'),
  ('MSFT',    'Microsoft Corporation',                       'US5949181045', 'stock',  'USD', 'US'),
  ('NVDA',    'NVIDIA Corporation',                          'US67066G1040', 'stock',  'USD', 'US'),
  ('AMZN',    'Amazon.com Inc.',                             'US0231351067', 'stock',  'USD', 'US'),
  ('TSLA',    'Tesla Inc.',                                  'US88160R1014', 'stock',  'USD', 'US'),
  ('GOOGL',   'Alphabet Inc. Class A',                       'US02079K3059', 'stock',  'USD', 'US'),
  ('AMAT',    'Applied Materials Inc.',                      'US0382221051', 'stock',  'USD', 'US'),
  -- akcie z pražské burzy
  ('CEZ',     'ČEZ a.s.',                                    'CZ0005112300', 'stock',  'CZK', 'PR'),
  ('KOMB',    'Komerční banka a.s.',                         'CZ0008019106', 'stock',  'CZK', 'PR'),
  -- ETF na burze Xetra
  ('EUNL',    'iShares Core MSCI World UCITS ETF USD (Acc)', 'IE00B4L5Y983', 'etf',    'EUR', 'XETRA'),
  ('SXR8',    'iShares Core S&P 500 UCITS ETF USD (Acc)',    'IE00B5BMR087', 'etf',    'EUR', 'XETRA'),
  ('VUSA',    'Vanguard S&P 500 UCITS ETF USD Dist',         'IE00B3XXRP09', 'etf',    'EUR', 'XETRA'),
  ('VWCE',    'Vanguard FTSE All-World UCITS ETF USD Acc',   'IE00BK5BQT80', 'etf',    'EUR', 'XETRA'),
  -- kryptoměny
  ('BTC-USD', 'Bitcoin',                                     null,           'crypto', 'USD', 'CC'),
  ('ETH-USD', 'Ethereum',                                    null,           'crypto', 'USD', 'CC')
on conflict do nothing;
