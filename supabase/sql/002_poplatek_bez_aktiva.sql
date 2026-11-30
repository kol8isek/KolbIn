-- 002: poplatek nemusí patřit k aktivu (krok 2.3).
--
-- Poplatek za konverzi měny, neaktivitu nebo vedení účtu se netýká žádného aktiva,
-- proto u transakce typu fee smí být id_asset prázdné. Nákup, prodej a dividenda
-- aktivum mít musí dál – hlídá to kontrolní omezení transaction_asset_required.
--
-- Skript jde spustit opakovaně a na ostrém serveru se spouští po 001.

begin;

alter table public.transaction
  alter column id_asset drop not null;

alter table public.transaction
  drop constraint if exists transaction_asset_required;

alter table public.transaction
  add constraint transaction_asset_required
  check (id_asset is not null or tx_type = 'fee');

commit;
