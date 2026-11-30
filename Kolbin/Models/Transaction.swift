import Foundation

// Řádek tabulky transaction – nákup, prodej, dividenda, nebo poplatek.
//
// Jak se jednotlivé typy ukládají (všechny částky jsou v měně obchodu currency):
//   nákup, prodej  quantity = počet kusů, price_per_unit = cena za kus, fee = poplatek brokerovi
//   dividenda      quantity = 1, price_per_unit = hrubá částka, fee = daň sražená v zahraničí
//   poplatek       quantity = 0, price_per_unit = 0, fee = částka poplatku; aktivum nemusí mít
// Peníze a množství jsou Decimal, aby se desetinná čísla nezkreslila.
struct Transaction: Identifiable, Hashable {
    let id: Int
    let portfolioId: Int
    let assetId: Int?               // nil jen u poplatku, který se netýká aktiva
    let type: TransactionType
    let quantity: Decimal
    let pricePerUnit: Decimal
    let fee: Decimal
    let currency: String            // měna obchodu (nemusí být stejná jako měna aktiva)
    let tradeDate: Date             // den obchodu (DateOnly – půlnoc v UTC)
    let externalId: String?         // identifikátor z výpisu nebo API (import, krok 7.3)
    let source: TransactionSource
    let importedAt: Date?
    let note: String?               // u poplatku jeho popis, např. „Konverze měny“
    let createdAt: Date

    // Pohyb peněz v měně obchodu: výdaj je záporný, příjem kladný.
    // Nákup −(kusy × cena + poplatek), prodej kusy × cena − poplatek,
    // dividenda hrubá částka − sražená daň, poplatek −částka.
    var amount: Decimal {
        switch type {
        case .buy: return -(quantity * pricePerUnit + fee)
        case .sell: return quantity * pricePerUnit - fee
        case .dividend: return quantity * pricePerUnit - fee
        case .fee: return -fee
        }
    }
}

// Převod z JSONu. Je zvlášť v extension, aby struct dál měl automatický inicializátor
// se všemi vlastnostmi (používají ho ukázková data a testy).
extension Transaction: Decodable {
    enum CodingKeys: String, CodingKey {
        case id = "id_transaction"
        case portfolioId = "id_portfolio"
        case assetId = "id_asset"
        case type = "tx_type"
        case quantity
        case pricePerUnit = "price_per_unit"
        case fee
        case currency
        case tradeDate = "trade_date"
        case externalId = "id_external"
        case source
        case importedAt = "imported_at"
        case note
        case createdAt = "created_at"
    }

    // Vlastní převod kvůli trade_date: přichází jako text „2026-10-21“ a převádí se
    // jedinou pomocnou funkcí DateOnly, aby se datum neposunulo o den.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(Int.self, forKey: .id)
        portfolioId = try container.decode(Int.self, forKey: .portfolioId)
        assetId = try container.decodeIfPresent(Int.self, forKey: .assetId)
        type = try container.decode(TransactionType.self, forKey: .type)
        quantity = try container.decode(Decimal.self, forKey: .quantity)
        pricePerUnit = try container.decode(Decimal.self, forKey: .pricePerUnit)
        fee = try container.decode(Decimal.self, forKey: .fee)
        currency = try container.decode(String.self, forKey: .currency)
        let dateText = try container.decode(String.self, forKey: .tradeDate)
        guard let date = DateOnly.date(from: dateText) else {
            throw DecodingError.dataCorruptedError(forKey: .tradeDate, in: container,
                                                   debugDescription: "Neplatné datum \(dateText)")
        }
        tradeDate = date
        externalId = try container.decodeIfPresent(String.self, forKey: .externalId)
        source = try container.decode(TransactionSource.self, forKey: .source)
        importedAt = try container.decodeIfPresent(Date.self, forKey: .importedAt)
        note = try container.decodeIfPresent(String.self, forKey: .note)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }
}

// Typ transakce – výčet tx_type v databázi.
enum TransactionType: String, Codable, CaseIterable {
    case buy, sell, dividend, fee

    // „Nákup“ – v nadpisu transakce a v přepínači formuláře.
    var title: String {
        switch self {
        case .buy: return "Nákup"
        case .sell: return "Prodej"
        case .dividend: return "Dividenda"
        case .fee: return "Poplatek"
        }
    }

    // „Nákupy“ – ve filtru seznamu transakcí.
    var pluralTitle: String {
        switch self {
        case .buy: return "Nákupy"
        case .sell: return "Prodeje"
        case .dividend: return "Dividendy"
        case .fee: return "Poplatky"
        }
    }

    // Ikona SF Symbols v dlaždici řádku (dostupná od iOS 14).
    var icon: String {
        switch self {
        case .buy: return "plus"
        case .sell: return "arrow.up.right"
        case .dividend: return "banknote"
        case .fee: return "doc.text"
        }
    }

    // Musí transakce patřit k aktivu? Poplatek nemusí (supabase/sql/002).
    var requiresAsset: Bool {
        self != .fee
    }
}

// Odkud transakce pochází – výčet tx_source v databázi.
enum TransactionSource: String, Codable {
    case manual, `import`, api
}

// Údaje pro uložení nové nebo opravené transakce. Nejsou tu id ani created_at
// (doplní databáze) a source zůstane výchozí manual.
struct TransactionInput: Encodable, Equatable {
    var portfolioId: Int
    var assetId: Int?
    var type: TransactionType
    var quantity: Decimal
    var pricePerUnit: Decimal
    var fee: Decimal
    var currency: String
    var tradeDate: Date
    var note: String?

    enum CodingKeys: String, CodingKey {
        case portfolioId = "id_portfolio"
        case assetId = "id_asset"
        case type = "tx_type"
        case quantity
        case pricePerUnit = "price_per_unit"
        case fee
        case currency
        case tradeDate = "trade_date"
        case note
    }

    // Vlastní převod: datum jako text „2026-10-21“ a prázdné aktivum a poznámka
    // jako null (jinak by je oprava transakce v databázi nesmazala).
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(portfolioId, forKey: .portfolioId)
        try container.encode(assetId, forKey: .assetId)
        try container.encode(type, forKey: .type)
        try container.encode(quantity, forKey: .quantity)
        try container.encode(pricePerUnit, forKey: .pricePerUnit)
        try container.encode(fee, forKey: .fee)
        try container.encode(currency, forKey: .currency)
        try container.encode(DateOnly.string(from: tradeDate), forKey: .tradeDate)
        try container.encode(note, forKey: .note)
    }
}
