import Foundation

// Přepočet částek na koruny kurzem ČNB.
//
// Ke každému dni se použije poslední kurz s datem nejpozději v ten den: o víkendech
// a svátcích ČNB kurz nevyhlašuje, platí tedy poslední předchozí (páteční).
// Přepočet: CZK = částka × rate / amount.
struct CurrencyConverter {
    // Měny, ve kterých se na některých burzách obchoduje v setinách hlavní měny:
    // pence v Londýně (GBX), agorot v Tel Avivu (ILA) a centy v Johannesburgu (ZAC).
    // ČNB jejich kurz nevyhlašuje, přepočítají se přes hlavní měnu: 100 GBX = 1 GBP.
    static let subunits: [String: String] = ["GBX": "GBP", "ILA": "ILS", "ZAC": "ZAR"]

    // Měna, jejíž kurz ČNB se pro přepočet použije: u setin hlavní měna, jinak ta samá.
    static func cnbCurrency(for currency: String) -> String {
        subunits[currency] ?? currency
    }

    // Kurzy podle měny, v každé měně seřazené od nejstaršího.
    private let ratesByCurrency: [String: [ExchangeRate]]

    init(rates: [ExchangeRate]) {
        // Dictionary(grouping:) roztřídí kurzy podle měny.
        ratesByCurrency = Dictionary(grouping: rates, by: \.currency)
            .mapValues { $0.sorted { $0.rateDate < $1.rateDate } }
    }

    // Kurz měny platný v daný den, nebo nil, když žádný starší kurz nemáme.
    func rate(for currency: String, on date: Date) -> ExchangeRate? {
        // Poslední kurz, který není novější než zadaný den.
        ratesByCurrency[currency]?.last { $0.rateDate <= date }
    }

    // Částka v korunách, nebo nil, když kurz chybí. Koruny se nepřepočítávají.
    func czk(_ amount: Decimal, currency: String, on date: Date) -> Decimal? {
        if currency == "CZK" {
            return amount
        }
        // Setiny měny (např. pence) se nejdřív převedou na hlavní měnu (libry).
        if let mainCurrency = Self.subunits[currency] {
            return czk(amount / 100, currency: mainCurrency, on: date)
        }
        guard let rate = rate(for: currency, on: date) else {
            return nil
        }
        return amount * rate.rate / Decimal(rate.amount)
    }
}
