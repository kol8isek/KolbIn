import Foundation

// Přepočet částek na koruny kurzem ČNB.
//
// Ke každému dni se použije poslední kurz s datem nejpozději v ten den: o víkendech
// a svátcích ČNB kurz nevyhlašuje, platí tedy poslední předchozí (páteční).
// Přepočet: CZK = částka × rate / amount.
struct CurrencyConverter {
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
        // Akcie na londýnské burze (LSE) se obchodují v pencích (GBX): 100 pencí = 1 libra.
        // ČNB kurz pencí nevyhlašuje, přepočítají se proto na libry.
        if currency == "GBX" {
            return czk(amount / 100, currency: "GBP", on: date)
        }
        guard let rate = rate(for: currency, on: date) else {
            return nil
        }
        return amount * rate.rate / Decimal(rate.amount)
    }
}
