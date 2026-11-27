# Design systém KolbInu

Vytaženo z Figmy (stránka „KolbIn · GUI“): kolekce barev „KolbIn · Barvy“ a „KolbIn · Barvy tmavé“, textové styly, rozměry a komponenty. Obrázky obrazovek jsou ve stejné složce jako PNG.

## Barvy

Každý token založ v `Assets.xcassets` jako Color Set s variantou Any (světlá) a Dark (tmavá). Název Color Setu je token v PascalCase: `bg/surface-2` → `BgSurface2`. Xcode 15 k nim vygeneruje symboly, takže v kódu stačí `Color(.bgSurface2)`. Jiné barvy v kódu nepoužívej, kromě systémových jako `.clear`.

| Token | Světlá | Tmavá | Použití |
|---|---|---|---|
| bg/canvas | #F3F5F8 | #000000 | pozadí obrazovky |
| bg/surface | #FFFFFF | #121417 | karty a panely |
| bg/surface-2 | #ECEFF3 | #1C1F23 | pole, čipy, segmenty |
| bg/surface-3 | #DFE4EA | #2A2F35 | neaktivní prvky |
| bg/brand | #06365C | #0B416E | hlavní značková plocha |
| bg/brand-soft | #E3ECF4 | #0F2A42 | jemný podklad značky |
| text/primary | #000000 | #FFFFFF | hlavní text a ikony |
| text/secondary | #515250 | #A3A5A2 | doplňkový text |
| text/tertiary | #8B8C8A | #6E706D | popisky, nápovědy |
| text/brand | #06365C | #8DBBE3 | odkazy, aktivní prvky |
| text/on-brand | #FFFFFF | #FFFFFF | text na značkové ploše |
| border/subtle | #E4E7EB | #24282D | jemné ohraničení |
| border/strong | #CDD2D8 | #3A4047 | výrazné ohraničení |
| button/primary | #06365C | #FFFFFF | hlavní tlačítko |
| button/on-primary | #FFFFFF | #000000 | text hlavního tlačítka |
| button/secondary | #E3ECF4 | #1C1F23 | vedlejší tlačítko |
| button/on-secondary | #06365C | #FFFFFF | text vedlejšího tlačítka |
| status/positive | #0E8A43 | #30D158 | zisk, růst |
| status/positive-soft | #E3F6EA | #0E2A19 | podklad zisku |
| status/negative | #D93A3F | #FF6B6B | ztráta, pokles |
| status/negative-soft | #FDEBEC | #33141A | podklad ztráty |
| status/warning | #A86400 | #FFB340 | upozornění |
| status/warning-soft | #FFF3DC | #2E2310 | podklad upozornění |
| chart/1 | #06365C | #5AA2E0 | graf – 1. řada |
| chart/2 | #2A78B5 | #2F7FC1 | graf – 2. řada |
| chart/3 | #8DB4D6 | #A9CDEB | graf – 3. řada |
| chart/4 | #515250 | #8B8C8A | graf – 4. řada |

Ve Figmě jsou ještě `bg/glass` (poloprůhledný panel spodní lišty) a `bg/scrim` (ztmavení pod sheetem). V aplikaci je nahradí systém (TabView, sheet), proto je nezakládej.

## Písmo

Ve Figmě je písmo Inter jen proto, že SF Pro se tam nevykresluje. V aplikaci použij systémové písmo (`.system(size:weight:)`) a u čísel `.monospacedDigit()`. Styly zapiš na jedno místo (např. `extension Font`), ať se velikosti neopakují po kódu.

| Styl | Velikost | Řez |
|---|---|---|
| Číslo/Hero | 40 | bold |
| Číslo/Velké | 32 | bold |
| Titulek/1 | 30 | bold |
| Titulek/2 | 22 | semibold |
| Titulek/3 | 18 | semibold |
| Text/Tučný | 16 | semibold |
| Text/Běžný | 16 | regular |
| Popis/Tučný | 14 | semibold |
| Popis/Běžný | 14 | regular |
| Drobný/Tučný | 12 | semibold |
| Drobný/Běžný | 12 | regular |
| Mikro/Tučný | 10 | semibold |
| Klávesnice | 32 | light (číslice při zadávání PINu) |

Velká čísla a titulky mají ve Figmě mírně zúžené prostrkání: Číslo/Hero −1,2, Číslo/Velké −0,8, Titulek/1 −0,6, Titulek/2 −0,3 (v SwiftUI `.tracking(...)`). U menších stylů ho vynech.

## Rozměry

- Obrazovka 393 × 852 bodů (iPhone 15 a 16).
- Obsah má zleva a zprava okraj 16 bodů (na některých vstupních obrazovkách 20, řiď se obrázkem), nahoře 8. Mezi sekcemi je mezera 16.
- Karta: pozadí `bg/surface`, zaoblení 24, vnitřní okraj 16, mezera mezi prvky 12 a jemný stín.
- Stín karty (Stín/Karta): tmavě modrá s průhledností 6 %, posun dolů 6, rozostření 20, k tomu černá 4 %, posun 1, rozostření 3. Plovoucí prvky (Stín/Plovoucí) mají 16 %, posun 14 a rozostření 36. V tmavém režimu stín skoro není vidět a nevadí to.
- Mezery ber ze stupnice 2, 4, 6, 8, 10, 12, 14, 16, 20, 24, 28, 32, 40, 48, 64, 80. Zaoblení je 8 až 32, nebo kapsle.

## Komponenty

Ve Figmě jsou tyto komponenty. Každou udělej jako samostatné SwiftUI view ve složce `DesignSystem/`:

- Tlačítko (hlavní a vedlejší)
- Čip
- Období – přepínač období grafu: 1D, měsíc, půl roku, rok, vše (popisky podle obrázků)
- Řádek aktiva
- Nadpis sekce
- Pole (textové pole)
- Přepínač
- Řádek nastavení
- Štítek
- Logo aplikace
- Karta

Tab bar a navigační lišta jsou v aplikaci systémové (TabView, NavigationStack). Stavový řádek a indikátor Home nekresli.

## Ikony a spodní lišta

Ikony ber ze SF Symbols. Spodní lišta má pět záložek:

| Záložka | SF Symbol |
|---|---|
| Přehled | house |
| Portfolia | briefcase |
| Sledované | star |
| Novinky | newspaper |
| Více | square.grid.2x2 |

Tlačítko „Pokračovat s Apple“ udělej přes `SignInWithAppleButton`. V tmavém režimu je bílé s černým textem, jak to vyžaduje Apple.
