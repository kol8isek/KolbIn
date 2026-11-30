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

    // Datum z roku, měsíce a dne (v poledne, aby se v žádném časovém pásmu neposunulo o den).
    private static func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        let components = DateComponents(year: year, month: month, day: day, hour: 12)
        return Calendar(identifier: .gregorian).date(from: components) ?? Date()
    }
}
