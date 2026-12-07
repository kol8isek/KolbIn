import Foundation

// Výpočty pro cenová upozornění: cena v měně cíle, splnění podmínky, kolik do cíle
// chybí, cílová cena z rychlé volby a kontrola cílové ceny ve formuláři.
// Nic tu nečte server ani obrazovku, proto jde všechno otestovat (PriceAlertTests).
enum PriceAlertCheck {
    // Rychlé volby cílové ceny v Novém upozornění (v procentech od aktuální ceny).
    static let presetPercents: [Decimal] = [2, 5, 10]

    // Poslední cena aktiva v měně cíle upozornění. V měně aktiva beze změny, v korunách
    // přepočtená kurzem ČNB ze dne ceny. nil, když kurz chybí nebo jde o jinou měnu
    // (aplikace nabízí jen koruny a měnu aktiva).
    static func price(of latest: PricePoint, assetCurrency: String, in currency: String,
                      converter: CurrencyConverter) -> Decimal? {
        if currency == assetCurrency {
            return latest.closePrice
        }
        if currency == "CZK" {
            return converter.czk(latest.closePrice, currency: assetCurrency, on: latest.priceDate)
        }
        return nil
    }

    // Je podmínka splněná? Cena přesně na cíli se počítá jako splnění.
    static func isMet(_ direction: AlertDirection, target: Decimal, price: Decimal) -> Bool {
        switch direction {
        case .above: return price >= target
        case .below: return price <= target
        }
    }

    // Upozornění, jejichž podmínka je podle posledních cen splněná, i s cenou v měně cíle.
    // Kontrolují se jen čekající upozornění (zapnutá a nesplněná). Aktivum bez ceny
    // nebo bez kurzu se přeskočí – zkontroluje se, až cena bude.
    static func metAlerts(_ alerts: [PriceAlert], assets: [Int: Asset],
                          prices: WatchlistPrices) -> [(alert: PriceAlert, price: Decimal)] {
        alerts.compactMap { alert in
            guard alert.isWaiting,
                  let asset = assets[alert.assetId],
                  let latest = prices.latest[alert.assetId],
                  let price = price(of: latest, assetCurrency: asset.currency, in: alert.currency,
                                    converter: prices.converter),
                  isMet(alert.direction, target: alert.targetPrice, price: price) else { return nil }
            return (alert, price)
        }
    }

    // Kolik do cíle chybí jako podíl aktuální ceny (0,036 = „chybí 3,6 %“).
    // U „nad“ (cíl − cena) / cena, u „pod“ (cena − cíl) / cena. Nula nebo záporné
    // číslo znamená, že cena cíle dosáhla.
    static func remaining(_ direction: AlertDirection, target: Decimal, price: Decimal) -> Decimal {
        guard price > 0 else { return 0 }
        switch direction {
        case .above: return (target - price) / price
        case .below: return (price - target) / price
        }
    }

    // Jak blízko je cena cíli, od 0 do 1, pro pruh na kartě: menší z obou cen
    // děleno větší. Pruh je tedy tím plnější, čím blíž je cena cíli, ať se čeká
    // na růst, nebo na pokles. Double stačí, jde jen o délku pruhu.
    static func progress(target: Decimal, price: Decimal) -> Double {
        let larger = max(target, price)
        guard larger > 0 else { return 0 }
        return NSDecimalNumber(decimal: min(target, price) / larger).doubleValue
    }

    // Cílová cena z rychlé volby: aktuální cena o percent procent výš (u „nad“),
    // nebo níž (u „pod“). Zaokrouhlí se, aby byla hezká: od 100 na celé jednotky,
    // od 1 na setiny (haléře, centy), levnější kryptoměny na 6 desetinných míst.
    static func presetTarget(price: Decimal, percent: Decimal, direction: AlertDirection) -> Decimal {
        let change = direction == .above ? percent : -percent
        let target = price * (100 + change) / 100
        let scale = price >= 100 ? 0 : (price >= 1 ? 2 : 6)
        return rounded(target, scale: scale)
    }

    // Rozdíl cílové a aktuální ceny jako podíl aktuální ceny (0,036 = „+3,6 %“).
    static func difference(target: Decimal, price: Decimal) -> Decimal {
        guard price > 0 else { return 0 }
        return (target - price) / price
    }

    // Kontrola cílové ceny před uložením. Vrátí českou hlášku, nebo nil, když je
    // vše v pořádku. target: zadaná cena (nil = text není číslo), price: aktuální cena
    // v měně cíle (nil = cenu zatím nemáme).
    static func validationError(target: Decimal?, price: Decimal?, direction: AlertDirection) -> String? {
        guard let target else {
            return "Zadejte cílovou cenu."
        }
        if target <= 0 {
            return "Cílová cena musí být větší než nula."
        }
        // Sloupec target_price je numeric(18,8).
        switch DecimalInput.sizeProblem(target, precision: 18, scale: 8) {
        case .tooManyDecimals:
            return "Cílová cena může mít nejvýš 8 desetinných míst."
        case .tooLarge:
            return "Cílová cena je příliš velká."
        case nil:
            break
        }
        guard let price else {
            return "Cenu aktiva zatím nemáme, upozornění proto nejde nastavit."
        }
        // Splněnou podmínku by kontrola hned ohlásila – takové upozornění nedává smysl.
        if isMet(direction, target: target, price: price) {
            return direction == .above
                ? "Cílová cena musí být vyšší než aktuální cena."
                : "Cílová cena musí být nižší než aktuální cena."
        }
        return nil
    }

    // Text notifikace: „Cena vzrostla nad 5 700 Kč. Aktuálně 5 712 Kč.“
    static func notificationBody(direction: AlertDirection, target: Decimal, price: Decimal,
                                 currency: String, locale: Locale = .current) -> String {
        "\(direction.metTitle) \(priceText(target, currency: currency, locale: locale)). "
            + "Aktuálně \(priceText(price, currency: currency, locale: locale))."
    }

    // Cena podle nastavení telefonu: „5 700 Kč“, „238,40 USD“, „0,1234 USD“.
    // Od 100 bez desetinných míst (pokud je cena celá), od 1 na setiny, levnější
    // až na 6 desetinných míst.
    static func priceText(_ value: Decimal, currency: String, locale: Locale = .current) -> String {
        let fractionDigits: ClosedRange<Int>
        if value >= 100 && value == rounded(value, scale: 0) {
            fractionDigits = 0...0
        } else if value >= 1 {
            fractionDigits = 2...2
        } else {
            fractionDigits = 2...6
        }
        // Kód měny („238,40 USD“), ne symbol – „US$“ by se pletl s jinými dolary.
        // Koruny jako „Kč“, stejně jako všude v aplikaci.
        let style = Decimal.FormatStyle.Currency(code: currency, locale: locale)
            .precision(.fractionLength(fractionDigits))
        return value.formatted(currency == "CZK" ? style : style.presentation(.isoCode))
    }

    // Zaokrouhlení Decimal na daný počet desetinných míst (matematicky, 0,5 nahoru).
    private static func rounded(_ value: Decimal, scale: Int) -> Decimal {
        var original = value
        var result = Decimal()
        NSDecimalRound(&result, &original, scale, .plain)
        return result
    }
}
