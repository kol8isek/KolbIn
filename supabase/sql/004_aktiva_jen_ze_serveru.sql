-- 004: aktiva vkládá jen server (krok 3.2).
--
-- Nová aktiva do společného seznamu vkládá jen serverová funkce asset-search
-- tajným klíčem (ten pravidla RLS obchází). Uživatelé aktiva už jen čtou,
-- aby nikdo nevložil chybný řádek, který by pak nešel opravit.
-- Do výčtu api_service přibude hodnota search, aby se hledání na burzách
-- počítalo do vlastního denního limitu, odděleně od cen.
--
-- Skript jde spustit opakovaně a na ostrém serveru se spouští po 003.

drop policy if exists aktiva_pridani on public.asset;

alter type public.api_service add value if not exists 'search';
