import Foundation

// Výpočty pro Detail aktiva: začátek období grafu, body grafu v korunách, vybraný
// den pod prstem a změna ceny za poslední obchodní den.
enum AssetChart {
    // Od kdy má server historii cen (HISTORY_FROM ve funkci prices) – začátek období Vše.
    static let historyStart = DateOnly.date(from: "2020-01-01") ?? .distantPast

    // Začátek období grafu. Na rozdíl od Přehledu nezáleží na prvním obchodu:
    // Vše ukazuje celou historii, kterou server má.
    static func startDate(for period: ChartPeriod, today: Date) -> Date {
        switch period {
        case .all:
            return historyStart
        case .day:
            // Graf 1D kreslí ceny během dne (IntradayChart). Denní ceny stačí za poslední
            // dva týdny – změna za den potřebuje předchozí obchodní den i po víkendu a svátcích.
            return DateOnly.calendar.date(byAdding: .day, value: -14, to: today) ?? today
        default:
            return PortfolioHistory.startDate(for: period, firstTrade: today, today: today)
        }
    }

    // Body grafu: cena každého dne přepočtená na koruny kurzem ČNB z toho dne
    // (CZK = cena × rate / amount). Den, pro který kurz chybí, se vynechá.
    static func points(prices: [PricePoint], currency: String, converter: CurrencyConverter) -> [ValuePoint] {
        prices.compactMap { price in
            guard let czk = converter.czk(price.closePrice, currency: currency, on: price.priceDate) else {
                return nil
            }
            return ValuePoint(date: price.priceDate, value: czk)
        }
    }

    // Bod grafu nejblíž dni pod prstem (chartXSelection vrací libovolný okamžik mezi dny).
    static func nearest(to date: Date, in points: [ValuePoint]) -> ValuePoint? {
        points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
    }

    // Změna za poslední obchodní den proti předchozí ceně v historii.
    //   percent: podíl v měně aktiva (0,024 = 2,4 %), stejně jako Dnešní pohyby na Přehledu,
    //   amount:  rozdíl cen v Kč kurzem ze dne poslední ceny.
    // nil, když předchozí cena nebo kurz chybí.
    static func dailyChange(latest: PricePoint, history: [PricePoint], currency: String,
                            converter: CurrencyConverter) -> (amount: Decimal, percent: Decimal)? {
        guard let previous = history.last(where: { $0.priceDate < latest.priceDate }),
              previous.closePrice > 0,
              let amount = converter.czk(latest.closePrice - previous.closePrice,
                                         currency: currency, on: latest.priceDate) else { return nil }
        return (amount, (latest.closePrice - previous.closePrice) / previous.closePrice)
    }
}
