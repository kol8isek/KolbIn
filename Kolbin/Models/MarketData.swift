import Foundation

// Řádek tabulky price_history – zavírací cena aktiva v jednom dni.
// Cena je vždy v měně aktiva (asset.currency). Načítají se jen sloupce, které aplikace
// potřebuje (id_asset, price_date, close_price).
struct PricePoint: Decodable, Equatable {
    let assetId: Int
    let priceDate: Date      // den (DateOnly – půlnoc v UTC)
    let closePrice: Decimal

    enum CodingKeys: String, CodingKey {
        case assetId = "id_asset"
        case priceDate = "price_date"
        case closePrice = "close_price"
    }

    init(assetId: Int, priceDate: Date, closePrice: Decimal) {
        self.assetId = assetId
        self.priceDate = priceDate
        self.closePrice = closePrice
    }

    // Datum přichází jako text „2026-11-27“ a převádí se jedinou funkcí DateOnly.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assetId = try container.decode(Int.self, forKey: .assetId)
        priceDate = try DateOnly.decode(from: container, forKey: .priceDate)
        closePrice = try container.decode(Decimal.self, forKey: .closePrice)
    }
}

// Řádek tabulky exchange_rate – kurz ČNB jedné měny v jednom dni.
// Přepočet na koruny: částka × rate / amount (u některých měn platí kurz za 100 jednotek).
struct ExchangeRate: Decodable, Equatable {
    let currency: String     // kód měny, např. „USD“
    let rateDate: Date       // den vyhlášení (DateOnly)
    let rate: Decimal
    let amount: Int          // za kolik jednotek měny kurz platí

    enum CodingKeys: String, CodingKey {
        case currency = "currency_code"
        case rateDate = "rate_date"
        case rate
        case amount
    }

    init(currency: String, rateDate: Date, rate: Decimal, amount: Int = 1) {
        self.currency = currency
        self.rateDate = rateDate
        self.rate = rate
        self.amount = amount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        currency = try container.decode(String.self, forKey: .currency)
        rateDate = try DateOnly.decode(from: container, forKey: .rateDate)
        rate = try container.decode(Decimal.self, forKey: .rate)
        amount = try container.decode(Int.self, forKey: .amount)
    }
}
