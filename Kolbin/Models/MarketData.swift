import Foundation

// Řádek tabulky price_history – zavírací cena aktiva v jednom dni.
// Cena je vždy v měně aktiva (asset.currency). Načítají se jen sloupce, které aplikace
// potřebuje (viz SupabasePriceProvider).
struct PricePoint: Decodable, Equatable {
    let assetId: Int
    let priceDate: Date      // den (DateOnly – půlnoc v UTC)
    let closePrice: Decimal
    let fetchedAt: Date?     // kdy server cenu naposledy stáhl (podle toho se pozná čerstvost)
    let source: String?      // odkud cena je: „eodhd“, u testovacích dat „test“

    enum CodingKeys: String, CodingKey {
        case assetId = "id_asset"
        case priceDate = "price_date"
        case closePrice = "close_price"
        case fetchedAt = "fetched_at"
        case source
    }

    init(assetId: Int, priceDate: Date, closePrice: Decimal, fetchedAt: Date? = nil, source: String? = nil) {
        self.assetId = assetId
        self.priceDate = priceDate
        self.closePrice = closePrice
        self.fetchedAt = fetchedAt
        self.source = source
    }

    // Datum přichází jako text „2026-11-27“ a převádí se jedinou funkcí DateOnly.
    // fetched_at a source posílá jen tabulka, odpověď funkce prices je nemá.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assetId = try container.decode(Int.self, forKey: .assetId)
        priceDate = try DateOnly.decode(from: container, forKey: .priceDate)
        closePrice = try container.decode(Decimal.self, forKey: .closePrice)
        fetchedAt = try container.decodeIfPresent(Date.self, forKey: .fetchedAt)
        source = try container.decodeIfPresent(String.self, forKey: .source)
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

// Řádek tabulky price_intraday – cena aktiva v jednom okamžiku posledního obchodního
// dne (graf 1D). Cena je v měně aktiva, stejně jako v price_history.
struct IntradayPoint: Decodable, Equatable {
    let assetId: Int
    let time: Date           // okamžik, ke kterému cena platí
    let price: Decimal

    enum CodingKeys: String, CodingKey {
        case assetId = "id_asset"
        case time = "price_time"
        case price
    }

    init(assetId: Int, time: Date, price: Decimal) {
        self.assetId = assetId
        self.time = time
        self.price = price
    }

    // Čas přichází jako text ve formátu ISO 8601 („2026-12-04T21:00:00+00:00“) a převádí
    // se tady: odpověď serverové funkce čte supabase-swift obyčejným JSONDecoderem, který
    // takový text na datum sám nepřevede.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        assetId = try container.decode(Int.self, forKey: .assetId)
        price = try container.decode(Decimal.self, forKey: .price)
        let text = try container.decode(String.self, forKey: .time)
        guard let time = Self.date(from: text) else {
            throw DecodingError.dataCorruptedError(forKey: .time, in: container,
                                                   debugDescription: "Neplatný čas \(text)")
        }
        self.time = time
    }

    // Převodníky času ve formátu ISO 8601: s desetinami sekundy („…21:00:00.000Z“, posílá
    // serverová funkce) a bez nich („…21:00:00+00:00“, posílá tabulka). Vytvoření
    // převodníku je pomalé, proto jsou jen dva pro celou aplikaci.
    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    private static let wholeSecondsFormatter = ISO8601DateFormatter()

    static func date(from text: String) -> Date? {
        fractionalFormatter.date(from: text) ?? wholeSecondsFormatter.date(from: text)
    }
}
