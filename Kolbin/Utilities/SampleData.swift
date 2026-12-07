import Foundation

// Ukázková data pro náhledy (#Preview), aby fungovaly bez sítě a bez přihlášení.
// Později z nich vyjde i ukázkový režim aplikace (funkce 15, krok 7.4).
enum SampleData {
    // Stejný seznam brokerů, jaký vkládá supabase/sql/001_vychozi_struktura.sql.
    static let brokers: [Broker] = [
        Broker(id: 1, name: "XTB", apiSupported: false),
        Broker(id: 2, name: "Trading 212", apiSupported: true),
        Broker(id: 3, name: "Fio e-Broker", apiSupported: false),
        Broker(id: 4, name: "Interactive Brokers", apiSupported: false),
        Broker(id: 5, name: "Revolut", apiSupported: false),
        Broker(id: 6, name: "Coinbase", apiSupported: false),
    ]

    // Ukázkový uživatel, kterému účty patří.
    private static let userId = UUID(uuidString: "00000000-0000-0000-0000-000000000001") ?? UUID()

    // Účty z návrhu ve Figmě (obrazovka Portfolia).
    static let portfolios: [Portfolio] = [
        Portfolio(id: 1, userId: userId, brokerId: 1, name: "XTB", baseCurrency: "CZK",
                  sortOrder: 0, createdAt: date(2022, 2, 3), note: "Akcie a ETF"),
        Portfolio(id: 2, userId: userId, brokerId: 2, name: "Trading 212", baseCurrency: "EUR",
                  sortOrder: 0, createdAt: date(2023, 6, 14), note: "Akcie"),
        Portfolio(id: 3, userId: userId, brokerId: 6, name: "Coinbase", baseCurrency: "USD",
                  sortOrder: 0, createdAt: date(2024, 1, 9), note: "Kryptoměny"),
    ]

    // Aktiva ze supabase/seed/testovaci_aktiva.sql (výběr).
    static let assets: [Asset] = [
        Asset(id: 1, isin: "US0378331005", symbol: "AAPL", name: "Apple Inc.", assetType: .stock,
              currency: "USD", exchange: "US", figi: nil, createdAt: date(2026, 11, 29)),
        Asset(id: 7, isin: "US0382221051", symbol: "AMAT", name: "Applied Materials Inc.", assetType: .stock,
              currency: "USD", exchange: "US", figi: nil, createdAt: date(2026, 11, 29)),
        Asset(id: 10, isin: "IE00B4L5Y983", symbol: "EUNL", name: "iShares Core MSCI World UCITS ETF USD (Acc)",
              assetType: .etf, currency: "EUR", exchange: "XETRA", figi: nil, createdAt: date(2026, 11, 29)),
        Asset(id: 14, isin: nil, symbol: "BTC-USD", name: "Bitcoin", assetType: .crypto,
              currency: "USD", exchange: "CC", figi: nil, createdAt: date(2026, 11, 29)),
    ]

    // Transakce účtů XTB (id 1) a Coinbase (id 3). Desetinná čísla jako podíl celých čísel
    // (23215 / 100 = 232,15), aby byla přesná – Decimal se nevytváří z Double.
    static let transactions: [Transaction] = [
        Transaction(id: 1, portfolioId: 1, assetId: 1, type: .buy, quantity: 12,
                    pricePerUnit: Decimal(23215) / 100, fee: 1, currency: "USD",
                    tradeDate: tradeDate("2026-10-21"), externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: date(2026, 10, 21)),
        Transaction(id: 2, portfolioId: 1, assetId: 10, type: .buy, quantity: 10,
                    pricePerUnit: Decimal(1045) / 10, fee: 0, currency: "EUR",
                    tradeDate: tradeDate("2026-09-30"), externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: date(2026, 9, 30)),
        Transaction(id: 3, portfolioId: 1, assetId: 1, type: .dividend, quantity: 1,
                    pricePerUnit: Decimal(312) / 100, fee: Decimal(47) / 100, currency: "USD",
                    tradeDate: tradeDate("2026-11-14"), externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: date(2026, 11, 14)),
        Transaction(id: 4, portfolioId: 1, assetId: nil, type: .fee, quantity: 0,
                    pricePerUnit: 0, fee: 38, currency: "CZK",
                    tradeDate: tradeDate("2026-10-02"), externalId: nil, source: .manual,
                    importedAt: nil, note: "Konverze měny", createdAt: date(2026, 10, 2)),
        Transaction(id: 5, portfolioId: 1, assetId: 1, type: .sell, quantity: 2,
                    pricePerUnit: 240, fee: 1, currency: "USD",
                    tradeDate: tradeDate("2026-11-20"), externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: date(2026, 11, 20)),
        Transaction(id: 6, portfolioId: 3, assetId: 14, type: .buy, quantity: Decimal(4) / 1000,
                    pricePerUnit: 104_000, fee: 0, currency: "USD",
                    tradeDate: tradeDate("2026-10-01"), externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: date(2026, 10, 1)),
    ]

    // Poslední ceny ukázkových aktiv (v měně aktiva).
    static let prices: [PricePoint] = [
        PricePoint(assetId: 1, priceDate: tradeDate("2026-11-27"), closePrice: Decimal(23840) / 100),
        PricePoint(assetId: 10, priceDate: tradeDate("2026-11-27"), closePrice: Decimal(10612) / 100),
        PricePoint(assetId: 14, priceDate: tradeDate("2026-11-29"), closePrice: 96_500),
    ]

    // Starší ceny ukázkových aktiv pro grafy: každý týden od 23. 9. 2026, o pár procent
    // níž než poslední cena (v promile), aby graf v náhledu stoupal a trochu kolísal.
    static let priceHistory: [PricePoint] = {
        let weeklyChange = [-80, -95, -60, -70, -40, -55, -20, -30, -10]
        let start = tradeDate("2026-09-23")
        var history: [PricePoint] = []
        for price in prices {
            for (week, change) in weeklyChange.enumerated() {
                let date = DateOnly.calendar.date(byAdding: .day, value: 7 * week, to: start) ?? start
                history.append(PricePoint(assetId: price.assetId, priceDate: date,
                                          closePrice: price.closePrice * Decimal(1000 + change) / 1000))
            }
        }
        return history
    }()

    // Ceny během posledního obchodního dne pro graf 1D, po 15 minutách v měně aktiva:
    // Apple 27. 11. od 14:30 do 21:00 UTC (burza v New Yorku), ETF 27. 11. od 8:00 do 16:30
    // UTC (Frankfurt) a bitcoin 24 hodin do 29. 11. 21:00 UTC. Poslední cena je stejná
    // jako v prices; dřív je cena o pár promile níž a trochu kolísá.
    static let intraday: [IntradayPoint] = {
        let wave = [0, 4, -3, 6, 2, -2]   // kolísání v promile
        // count cen po 15 minutách, poslední v okamžiku end.
        func day(assetId: Int, end: String, count: Int) -> [IntradayPoint] {
            guard let last = prices.first(where: { $0.assetId == assetId }),
                  let endTime = IntradayPoint.date(from: end) else { return [] }
            return (0..<count).map { index in
                let quartersToEnd = count - 1 - index
                let change = -(quartersToEnd * 30) / count + wave[quartersToEnd % wave.count]
                return IntradayPoint(assetId: assetId,
                                     time: endTime.addingTimeInterval(TimeInterval(-quartersToEnd * 15 * 60)),
                                     price: last.closePrice * Decimal(1000 + change) / 1000)
            }
        }
        return day(assetId: 1, end: "2026-11-27T21:00:00Z", count: 27)
            + day(assetId: 10, end: "2026-11-27T16:30:00Z", count: 35)
            + day(assetId: 14, end: "2026-11-29T21:00:00Z", count: 96)
    }()

    // Kurzy ČNB pro ukázkové transakce a ceny.
    static let rates: [ExchangeRate] = [
        ExchangeRate(currency: "USD", rateDate: tradeDate("2026-09-30"), rate: Decimal(22710) / 1000),
        ExchangeRate(currency: "EUR", rateDate: tradeDate("2026-09-30"), rate: Decimal(24680) / 1000),
        ExchangeRate(currency: "USD", rateDate: tradeDate("2026-11-27"), rate: Decimal(23120) / 1000),
        ExchangeRate(currency: "EUR", rateDate: tradeDate("2026-11-27"), rate: Decimal(24350) / 1000),
    ]

    // Seznamy sledovaných (obrazovka Sledované). Apple je ve dvou seznamech, v tabulce
    // asset je ale pořád jednou. V seznamech jsou jen aktiva s ukázkovou cenou, aby se
    // náhled neptal serveru.
    static let watchlists: [Watchlist] = [
        Watchlist(id: 1, userId: userId, name: "Technologie", sortOrder: 0, createdAt: date(2026, 11, 30)),
        Watchlist(id: 2, userId: userId, name: "Dlouhodobě", sortOrder: 0, createdAt: date(2026, 12, 1)),
    ]

    static let watchlistItems: [WatchlistItem] = [
        WatchlistItem(watchlistId: 1, assetId: 1, sortOrder: 0, addedAt: date(2026, 11, 30)),
        WatchlistItem(watchlistId: 1, assetId: 14, sortOrder: 0, addedAt: date(2026, 12, 2)),
        WatchlistItem(watchlistId: 2, assetId: 10, sortOrder: 0, addedAt: date(2026, 12, 1)),
        WatchlistItem(watchlistId: 2, assetId: 1, sortOrder: 0, addedAt: date(2026, 12, 3)),
    ]

    // Cenová upozornění (Sledované, část Upozornění). Cíle jsou kousek od ukázkových cen:
    // Apple 238,40 USD ≈ 5 512 Kč, bitcoin 96 500 USD, ETF 106,12 EUR. Poslední upozornění
    // je splněné, ETF má vypnuté.
    static let priceAlerts: [PriceAlert] = [
        PriceAlert(id: 1, assetId: 1, targetPrice: 5700, currency: "CZK", direction: .above, isActive: true,
                   createdAt: date(2026, 12, 2), triggeredAt: nil),
        PriceAlert(id: 2, assetId: 14, targetPrice: 90_000, currency: "USD", direction: .below, isActive: true,
                   createdAt: date(2026, 12, 3), triggeredAt: nil),
        PriceAlert(id: 3, assetId: 10, targetPrice: 110, currency: "EUR", direction: .above, isActive: false,
                   createdAt: date(2026, 11, 30), triggeredAt: nil),
        PriceAlert(id: 4, assetId: 1, targetPrice: 5300, currency: "CZK", direction: .below, isActive: false,
                   createdAt: date(2026, 11, 20), triggeredAt: date(2026, 12, 4)),
    ]

    // Den obchodu z textu, stejně jako přichází z databáze.
    private static func tradeDate(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }

    // Datum z roku, měsíce a dne (v poledne, aby se v žádném časovém pásmu neposunulo o den).
    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        return Calendar(identifier: .gregorian).date(from: components) ?? Date()
    }
}
