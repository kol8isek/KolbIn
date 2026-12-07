# Kolbin – pokyny pro Claude

Zadání a pravidla pro vývoj iOS aplikace Kolbin, mé maturitní práce. Piš mi česky.

## Jak spolu pracujeme

- Jsem student a aplikaci budu obhajovat u maturity. Swift a SwiftUI se teprve učím (dosud jsem dělal hlavně SQL). Kód proto musím umět vysvětlit: piš ho jednoduše a čitelně, bez abstrakcí do zásoby, a u netriviálních míst přidej krátký český komentář.
- Kód patří mně. V části, na které právě pracuješ, ho drž v pořádku – opakující se kód, který sám píšeš, klidně sluč. Chování hotových částí mimo aktuální krok bez dotazu neměň; když tam najdeš chybu, napiš mi ji.
- Pracujeme po krocích z kapitoly **Plán**. Krok dokonči celý a běžné překážky (chyba při buildu, chybějící složka, překlep) vyřeš sám. Zastav se jen tehdy, když potřebuješ moje rozhodnutí nebo něco, co musím udělat já (spustit SQL, nastavit něco v administraci Supabase, přidat soubor v Xcode). Po dokončení kroku napiš shrnutí a na další krok sám nepokračuj – každý krok si chci vyzkoušet v simulátoru a zapsat do časového plánu práce.
- Bez ptaní smíš: číst soubory projektu, vytvářet a upravovat soubory aplikace, zapisovat je do `project.pbxproj`, spouštět build, testy a aplikaci v simulátoru, `git status`, `git diff` a screenshot simulátoru.
- Zeptej se předem, než přidáš nebo aktualizuješ balíček, změníš nastavení projektu nad rámec kroku (bundle ID, podepisování, capabilities, verze Swiftu), smažeš soubor, který krok výslovně neuvádí, nebo navrhneš změnu databáze. Commit udělej, až ti po vyzkoušení napíšu, že krok funguje. Push jen na můj pokyn.
- Když si dokumentace a Figma odporují nebo nějaký údaj chybí, zeptej se. Funkce, které nejsou v `Docs/Pozadavky_na_system.txt`, nepřidávej.
- Po dokončení kroku ho v Plánu zaškrtni a doplň datum. Ostatní části tohoto souboru měň jen po dohodě se mnou.

## Shrnutí po kroku

Shrnutí čtu, aniž bych viděl tvoje příkazy a soubory, které jsi otevřel. Piš celými větami, jednoduše a nejdůležitější věci dej na začátek:

1. co aplikace nově umí a jak to vyzkouším (kam kliknout, s jakým účtem),
2. které soubory přibyly nebo se změnily, ke každému jedna věta,
3. nové pojmy, které jsem v kódu ještě neviděl (např. `@Observable`, `async/await`), každý dvěma třemi větami, abych je uměl vysvětlit u obhajoby,
4. co musím udělat já,
5. návrh commit zprávy v češtině.

Nepoužívej zkratky ani názvy, které sis během práce vymyslel.

## O aplikaci

Kolbin spojí investice od více brokerů (XTB, Trading 212, kryptoburzy…) na jedno místo: celková hodnota, výkonnost jednotlivých účtů, grafy včetně průběhu dne (1D), watchlisty, cenová upozornění, novinky se shrnutím od AI, podklady pro daně a import výpisů. Bude zdarma na App Store. Název „Kolbin“ je pracovní a možná se změní, proto ho v kódu neopakuj víc, než je nutné.

Podrobnosti:

- `Docs/Pozadavky_na_system.txt` – 16 funkcí s prioritou a kritériem „Hotovo, když“, nefunkční požadavky.
- `Docs/Struktura_databaze.txt` – popis 19 tabulek a co je uložené kde.
- `Docs/Externi_API.txt` – serverové funkce a externí rozhraní (EODHD, ČNB, OpenFIGI, Anthropic, Finnhub, Trading 212).
- `supabase/sql/001_vychozi_struktura.sql` – skutečná struktura databáze včetně výčtů a pravidel RLS. Modely v aplikaci piš podle něj.
- `Design/` – obrazovky z Figmy a `Design/design-system.md` (barvy, písmo, rozměry, komponenty).

`Docs/` je kopie dokumentace k maturitě (verze 2.2, stav k 15. 11. 2026), originál vedu jinde. Neupravuj ji; když najdeš rozpor s kódem, napiš mi ho. Kde se dokumentace liší od tohoto souboru (vývojové prostředí, verze knihoven, sestavení pro App Store, kdo vkládá aktiva), platí tento soubor.

## Technická omezení

Vyvíjím na Macu s **Xcode 27.2** (macOS 26). Platí tohle:

- Deployment target je iOS 17.0. Aplikace je jen pro iPhone a jen na výšku, stejně jako návrh ve Figmě.
- Kód musí běžet na iOS 17. API z iOS 18 a novějších (např. Liquid Glass z iOS 26) smíš použít jen uvnitř `if #available(iOS …, *)` nebo `@available` a vždy s jednoduchou náhradou pro starší iOS – uživatel na starším iOS dostane trochu jiný vzhled, ne chybu. Takových míst drž málo a schovej je do jednoho pomocného modifikátoru nebo komponenty, ne rozeseté po obrazovkách. Co nejde podmínit, nepoužívej vůbec: `#Unique` a `#Index` v SwiftData (mění databázi), Swift Testing. Když si nejsi jistý, od které verze iOS nějaké API existuje, ověř to, nebo vyber starší řešení.
- Jako podklad smíš číst skilly ze `swift-ios-skills` (github.com/dpearson2699/swift-ios-skills, staženo mimo projekt, neinstalovat). Cílí na iOS 26 a Swift 6.3, proto jejich rady převeď na iOS 17 a Swift 5 podle pravidel výše a kód z nich nekopíruj.
- Použít můžeš SwiftUI pro iOS 17 (`@Observable`, `@Bindable`, `NavigationStack`, `ContentUnavailableView`), SwiftData, Swift Charts (i `SectorMark` a `chartXSelection`) a `#Preview`.
- Projekt je v jazykovém režimu Swift 5. Nepřepínej ho na Swift 6 – jeho přísné kontroly souběžnosti by kód zbytečně zkomplikovaly.
- Testy piš v XCTest (tak to stojí v dokumentaci), ne ve Swift Testing.
- Knihovna **supabase-swift je zamčená na přesně 2.55.8** (nejnovější verze 2.x k 27. 11. 2026). Jinou verzi, ani verzi 3, bez dohody nenasazuj. Verze knihoven, které supabase-swift používá, drží `Package.resolved`; ten patří do Gitu.
- Projekt používá klasické skupiny, takže soubor, který vytvoříš mimo Xcode, se do projektu sám nepřidá. Nový `.swift` soubor proto zapiš do `project.pbxproj` (PBXFileReference, PBXBuildFile, skupina a fáze Sources) a ověř to `plutil -lint` a buildem. Když se to dvakrát nepovede, napiš mi a soubor přidám v Xcode ručně. Barvy a obrázky uvnitř `Assets.xcassets` se do projektu dostanou samy.
- Když po úpravě `project.pbxproj` Xcode ohlásí, že se projekt změnil na disku, mám zvolit „Revert“ (načíst verzi z disku). Připomeň mi to ve shrnutí.
- Build pro App Store sestavím v Xcode 27 na tomhle Macu. Projekt přesto nesmí záviset na konkrétním počítači: žádné absolutní cesty ani vlastní skripty ve fázích buildu.

Build (ověřeno 27. 11. 2026):

```bash
xcodebuild -project Kolbin.xcodeproj -scheme Kolbin -destination 'generic/platform=iOS Simulator' -quiet build
```

Testy:

```bash
xcodebuild -project Kolbin.xcodeproj -scheme Kolbin -destination 'platform=iOS Simulator,name=iPhone 18 Pro' -quiet test
```

Kdyby simulátor iPhone 18 Pro chyběl, najdi jiný přes `xcrun simctl list devices available`.

Kontrola vzhledu: když mám obrazovku otevřenou v simulátoru, udělej `xcrun simctl io booted screenshot /tmp/kolbin.png`, prohlédni si ho a porovnej s PNG v `Design/`. Simulátory tu mají jiný rozměr než návrh (iPhone 18 Pro 402 × 874 bodů proti 393 × 852), proto porovnávej rozložení a vzhled, ne pixely.

## Architektura

- **Server** je Supabase. Během vývoje běží hostovaná Supabase Free (Frankfurt, jen testovací data), ostrý provoz poběží na mém VPS. Adresa serveru a veřejný klíč jsou v aplikaci na jediném místě (`Config/SupabaseConfig.swift`), protože při přechodu na VPS se mění jen tyhle dvě hodnoty. Když server neodpovídá, může být vývojový projekt uspaný (Free se po týdnu bez aktivity uspí) – řekni mi a probudím ho.
- **Data uživatele** – tabulky profile, portfolio, transaction, watchlist, watchlist_item, price_alert, import_profile, import_column_map, import_type_map a broker_connection – jsou jen na serveru. Aplikace je čte a zapisuje přímo přes supabase-swift a to, kdo vidí který řádek, hlídají pravidla RLS v databázi. Při vkládání neposílej `user_id`, doplní ho databáze (`default auth.uid()`).
- **Číselníky** broker a asset jsou společné pro všechny a uživatelé je jen čtou. Aktivum se pozná podle ISINu, kryptoměna podle symbolu a burzy. Nová aktiva vkládá jen serverová funkce `asset-search`, aby do společného seznamu nikdo nevložil chybný řádek, který by pak nešel opravit. Pravidlo `aktiva_pridani` zrušil soubor 004, takže uživatelé aktiva jen čtou.
- **Tržní data** – price_history, price_intraday, exchange_rate, news_item, news_item_asset a ai_summary – jsou společná mezipaměť na serveru. Plní je jen serverové funkce, aplikace je jen čte. Telefon má jejich kopii v SwiftData, a to jen pro aktiva, která uživatel drží nebo sleduje; při odhlášení se kopie smaže. Data hledej nejdřív v telefonu, pak v tabulce na serveru; serverovou funkci volej, jen když čerstvá data chybí.
- **Externí rozhraní** (EODHD, ČNB, OpenFIGI, Anthropic, Finnhub) volají jen serverové funkce s mými klíči, aplikace nikdy přímo. Zdroj cen schovej za protokol (např. `PriceProvider`), aby šel vyměnit.
- **Výpočty**
  - Peníze a množství vždy jako `Decimal`, nikdy `Double`; zaokrouhluj až při zobrazení.
  - Držené množství ani průměrnou cenu neukládej, vždy je spočítej z transakcí. Nákup přepočítá průměrnou cenu váženým průměrem; prodej sníží počet kusů, ale průměrnou cenu zbytku nezmění.
  - Na koruny přepočítávej jako částka × rate / amount kurzem ČNB z data obchodu. O víkendech a svátcích platí poslední předchozí kurz.
  - Hodnota se počítá z poslední denní ceny; ceny během dne slouží jen grafu 1D.
  - Pozice, FIFO a přepočet měn pokryj testy XCTest.
- **Klíč k Trading 212** je jediný klíč, který zadává uživatel, a ukládá se do Keychain.
- **Dotazy na server:** přehled portfolia o 20 aktivech smí poslat nejvýš dva dotazy, proto ceny a kurzy načítej najednou (`.in("id_asset", values: ...)`), ne po jednom.
- **Chyby** nesmí shodit aplikaci; uživatel dostane srozumitelnou českou hlášku. Mimo start aplikace nepoužívej `try!` ani `fatalError`.

### Supabase v kódu

- Ke každé tabulce struct, která odpovídá řádku, s explicitními `CodingKeys` (sloupce jsou snake_case). Pro vkládání zvláštní `Encodable` struct bez `id`, `user_id` a `created_at`.
- `numeric` dekóduj do `Decimal` a jednou testem ověř, že se hodnota jako 0.1 nezkreslí. Kdyby ano, načítej sloupec jako text (`quantity::text`) a převeď ho sám.
- Sloupce typu `date` (trade_date, price_date, rate_date) přicházejí jako text `YYYY-MM-DD`. Převáděj je jednou pomocnou funkcí s pevnou časovou zónou, ať se datum neposune o den.
- Serverové funkce volej přes `supabase.functions.invoke(...)`. Jejich kód je v `supabase/functions/<název>/index.ts` (TypeScript, Deno). Navržené názvy: `prices`, `intraday`, `asset-search`, `news`, `delete-account` a plánované `cnb-rates` a `refresh-prices`. Funkce ověří přihlášeného uživatele, započítá dotaz do `api_usage` a do mezipaměti zapisuje servisním klíčem z proměnných prostředí. Nasazuji je já – napiš mi přesný postup.
- AI shrnutí ve funkci `news`: oficiální SDK Anthropic (`npm:@anthropic-ai/sdk`) a model `claude-haiku-5-5` s vypnutým uvažováním (thinking) – shrnutí ho nepotřebuje a odhad nákladů v dokumentaci s ním nepočítá. Pozor: u tohoto modelu je uvažování zapnuté i tehdy, když parametr `thinking` vynecháš; vypíná se výslovně `thinking: {type: "disabled"}`, a to jen při úsilí (effort) `high` nebo nižším (výchozí `medium` vyhovuje). Přesné volání v SDK ověř v aktuální dokumentaci, neodhaduj ho. Když shrnutí nevznikne, novinka se zobrazí bez něj.
- **Změny databáze** jen novým číslovaným souborem `supabase/sql/002_popis.sql`, `003_…`. Starší soubory neměň: na VPS se spustí popořadě a musí vytvořit stejnou databázi. Spouštím je já v SQL Editoru. Testovací data patří do `supabase/seed/` a na ostrý server se nespouští.

## Bezpečnost

V aplikaci a v repozitáři smí být jen adresa projektu a veřejný klíč (publishable / anon). Ten je určený ke zveřejnění, data chrání přihlášení a RLS. Nepatří tam tajný klíč (secret / service_role), heslo k databázi, klíče k EODHD, Anthropic, Finnhub ani OpenFIGI, ani hesla testovacích účtů – ty jsou jen v tajných proměnných serverových funkcí a u mě. Soubory s hesly (`.env`, `*secrets*`) nečti a jejich obsah nevypisuj; kdybys takový soubor v projektu našel, upozorni mě.

## Design

Návrh je ve Figmě: 26 obrazovek 393 × 852 bodů ve světlé i tmavé verzi. Exporty jsou v `Design/`; tmavá verze má k názvu připojeno „ · tmavý“ (`Přehled.png`, `Přehled · tmavý.png`). Před prací na obrazovce si prohlédni obě verze. Barvy, písmo, rozměry, komponenty a ikony jsou v `Design/design-system.md`.

- Návrh napodob nativními prvky iOS (NavigationStack, TabView, List nebo ScrollView, sheet, alert, `SignInWithAppleButton`), ne pixel po pixelu. Stavový řádek a indikátor Home jsou na obrázcích jen maketa.
- Texty jsou česky. Čísla, měny a data formátuj podle nastavení telefonu (`.formatted(...)`), nikdy ručním skládáním řetězců.
- Obrazovky, které ve Figmě nejsou (úprava transakce, smazání účtu, nový watchlist), poskládej ze stejných komponent.

| PNG v `Design/` | Co to je v aplikaci | Funkce | Krok |
|---|---|---|---|
| Úvod | první obrazovka bez přihlášení | 1 | 1.1 |
| Přihlášení | e-mail a heslo | 1 | 1.1 |
| Registrace | | 1 | 1.2 |
| Ověření e-mailu | šestimístný kód | 1 | 1.2 |
| Obnova hesla | | 1 | 1.2 |
| Nastavení zabezpečení | Face ID a PIN | 1 | 1.4 |
| Vytvoření PINu | | 1 | 1.4 |
| Odemknutí aplikace | | 1 | 1.4 |
| Přidání dat | „Jak chcete začít?“ po registraci | 13, 15, 16 | 7.4 |
| Přehled | záložka Přehled | 5, 8 | 4.1 |
| Portfolia | záložka Portfolia | 2 | 2.1 |
| Detail účtu · XTB | detail portfolia (XTB je příklad) | 2, 5 | 2.4 |
| Transakce | transakce portfolia | 4 | 2.3 |
| Nová transakce | přidání a úprava transakce | 4 | 2.3 |
| Hledání | vyhledání aktiva | 3 | 2.2, 3.2 |
| Detail aktiva · Apple | detail aktiva (Apple je příklad) | 3, 6, 8, 11 | 4.2 |
| Složení portfolia | koláčový graf | 8 | 4.4 |
| Sledované | záložka Sledované, část Seznamy | 9 | 5.1 |
| Cenová upozornění | záložka Sledované, část Upozornění | 10 | 5.2 |
| Nové upozornění | otevírá se z detailu aktiva | 10 | 5.2 |
| Novinky | záložka Novinky | 11 | 6.1 |
| Více | záložka Více | – | 7.1 |
| Zdroje dat | z Více | 6 | 7.1 |
| Daňové podklady | z Více | 12 | 7.2 |
| Import výpisu | z Více a z Přidání dat | 13 | 7.3 |
| Záloha a obnova | z Více | 14 | 7.5 |

Rámec „Přihlášení (rozpracovaný návrh)“ je můj starý pokus, ignoruj ho.

## Struktura projektu

```
CLAUDE.md
Kolbin.xcodeproj
Kolbin/               kód aplikace (skupiny v Xcode odpovídají složkám)
  App/                vstup aplikace, kořenové view, TabView
  Config/             adresa serveru a veřejný klíč
  DesignSystem/       barvy, písmo, společné komponenty
  Models/             struktury tabulek serveru, SwiftData modely mezipaměti
  Services/           práce se serverem a výpočty
  Features/           obrazovky: Auth, Overview, Portfolios, Asset, Watchlist, News, More
  Utilities/          formátování, data, Keychain, ukázková data
  Assets.xcassets
Design/               PNG z Figmy a design-system.md
Docs/                 dokumentace (neupravovat)
supabase/sql/         číslované SQL soubory
supabase/seed/        testovací data jen pro vývojový server
supabase/functions/   serverové funkce
```

Prázdné složky drží v Gitu soubor `.gitkeep`. Až ve složce bude jiný soubor, `.gitkeep` z ní smíš bez ptaní smazat.

Názvy v kódu jsou anglicky a odpovídají databázi (Portfolio, Transaction, Asset…), texty v aplikaci a komentáře česky. Ukázková data pro funkci 15 poslouží i pro `#Preview`, takže náhledy fungují bez sítě.

## Plán

Každý krok končí aplikací, která jde spustit.

**Před začátkem**

- [x] Dokumentace 2.2 a Figma (26 obrazovek, světlá i tmavá verze)
- [x] Databáze 001 ověřená včetně RLS se dvěma účty (10. 11. 2026, Supabase ve WSL)
- [x] Hostovaná Supabase Free: spuštěný 001, založený testovací účet (potvrzeno 15. 11. 2026)
- [x] supabase-swift v projektu a fungující testovací přihlášení (ContentView) (15. 11. 2026)

**0. Základ**

- [x] 0.1 (15. 11. 2026) Git a `.gitignore` (DerivedData, xcuserdata, .DS_Store, build/, .env, *secrets*; `Package.resolved` se ignorovat nesmí). Složky podle struktury projektu. Deployment target 17.0, jen iPhone na výšku, vývojový jazyk čeština (`CFBundleDevelopmentRegion` = cs), aby i systémové prvky jako „Zrušit“ byly česky.
- [x] 0.2 (27. 11. 2026) Design systém: barvy v Assets.xcassets, písmo, komponenty a jeden `#Preview` se všemi komponentami ve světlé i tmavé verzi.
- [x] 0.3 (27. 11. 2026) Napojení: adresu a klíč přesuň ze `SupabaseKlient.swift` do `Config/SupabaseConfig.swift`, služba pro účet (`@Observable`) se stavem přihlášení, kořenové view (nepřihlášen → Úvod, přihlášen → TabView s pěti zatím prázdnými záložkami).

**1. Účet (funkce 1)**

- [x] 1.1 (27. 11. 2026) Úvod, přihlášení e-mailem, odhlášení (dočasně ve Více). Testovací ContentView smaž.
- [x] 1.2 (27. 11. 2026) Registrace, ověření e-mailu šestimístným kódem, obnova hesla odkazem v e-mailu. Napiš mi, co nastavit v Supabase (šablony e-mailů, adresu pro návrat do aplikace). Bundle ID je `io.github.kol8isek.portfolio`, adresa pro návrat `io.github.kol8isek.portfolio://obnova-hesla`. E-maily posílá vlastní SMTP (Gmail s heslem aplikace, jen pro vývoj), šablony a postup nastavení jsou v `supabase/templates/`.
- [ ] 1.3 Přihlášení přes Apple – až budu mít Apple Developer Program.
- [x] 1.4 (29. 11. 2026) Nastavení zabezpečení, vytvoření PINu, odemknutí aplikace (Face ID přes LocalAuthentication, PIN jen jako hash v Keychain).
- [x] 1.5 (29. 11. 2026) Smazání účtu (serverová funkce `delete-account`).

**2. Portfolia a transakce (funkce 2–5)**

- [x] 2.1 (29. 11. 2026) Portfolia: seznam, založení, přejmenování, smazání s potvrzením; broker ze seznamu, nebo žádný.
- [x] 2.2 (29. 11. 2026) Hledání aktiva, zatím jen v tabulce asset (testovací aktiva v `supabase/seed/`).
- [x] 2.3 (30. 11. 2026) Transakce a Nová transakce: přidání, oprava, smazání.
- [x] 2.4 (30. 11. 2026) Detail účtu: pozice, průměrná cena, hodnota, zisk v Kč a v % (ceny zatím z testovacích dat). Výpočty s testy.

**3. Tržní data ze serveru (funkce 6, 7)**

- [x] 3.1 (1. 12. 2026) Funkce `cnb-rates` s denním spouštěním; přepočet měn v aplikaci.
- [x] 3.2 (1. 12. 2026) Funkce `prices` (EODHD, dávkově, historii jen jednou) a `asset-search` (EODHD a OpenFIGI). Pro vývoj stačí klíč „demo“, funguje třeba pro AAPL.US a BTC-USD.CC. Nová aktiva vkládá jen `asset-search` servisním klíčem; soubor `004_aktiva_jen_ze_serveru.sql` zruší pravidlo `aktiva_pridani`, takže uživatelé aktiva už jen čtou.
- [x] 3.3 (1. 12. 2026) Kopie tržních dat v SwiftData; čtení telefon → server → funkce.

**4. Přehled a grafy (funkce 5, 8)**

- [x] 4.1 (5. 12. 2026) Přehled: celková hodnota, zisk, graf hodnoty portfolia (měsíc, půl roku, rok, vše).
- [x] 4.2 (5. 12. 2026) Detail aktiva: graf ceny, pozice, místo pro novinky, tlačítko Upozornění.
- [x] 4.3 (6. 12. 2026) Graf 1D aktiva i portfolia (funkce `intraday`, kroky po 15 minutách; u portfolia pro každý okamžik poslední známá cena každého aktiva).
- [x] 4.4 (6. 12. 2026) Složení portfolia (koláčový graf `SectorMark`).

**5. Sledování (funkce 9, 10)**

- [x] 5.1 (6. 12. 2026) Sledované: watchlisty, přepínač „Seznamy | Upozornění“.
- [x] 5.2 (7. 12. 2026) Nové upozornění a Cenová upozornění; lokální notifikace a kontrola cen na pozadí (BGAppRefreshTask). Splněné upozornění se neopakuje.

**6. Novinky (funkce 11)**

- [ ] 6.1 Funkce `news` (zprávy a AI shrnutí, každý článek jen jednou pro všechny), obrazovka Novinky a novinky v detailu aktiva.

**7. Nástroje**

- [ ] 7.1 Více a Zdroje dat (stav zdrojů, denní limit z `api_usage`).
- [ ] 7.2 Daňové podklady: FIFO, dividendy a poplatky, export CSV, trvale viditelné upozornění (funkce 12).
- [ ] 7.3 Import výpisu: profily importu, náhled nových, duplicitních a nerozpoznaných řádků (funkce 13).
- [ ] 7.4 Přidání dat („Jak chcete začít?“ po registraci) a ukázkový režim (funkce 15).
- [ ] 7.5 Až zbude čas: záloha a obnova (funkce 14), napojení na Trading 212 (funkce 16), měna celé aplikace (CZK, EUR, USD ve Více, uložená v `profile.base_currency`; přepočet přes koruny kurzy ČNB podle stejných pravidel, daňové podklady zůstanou v Kč). Měnu aplikace nejdřív doplním do požadavků.

**8. Před odevzdáním**

- [ ] Test RLS se dvěma účty, přechod na VPS (SQL popořadě, funkce, klíče), build pro App Store v Xcode 27, TestFlight, App Store.
