import Foundation

// Řádek tabulky portfolio – jeden účet u brokera (v aplikaci se mu říká „účet“).
// Hashable: portfolio jde použít jako cíl navigace (NavigationLink(value:)).
struct Portfolio: Codable, Identifiable, Hashable {
    let id: Int
    let userId: UUID
    let brokerId: Int?          // nil = broker, který v seznamu není
    let name: String            // název zadaný uživatelem, u jednoho uživatele jedinečný
    let baseCurrency: String    // měna účtu, např. „CZK“
    let sortOrder: Int          // pořadí v seznamu
    let createdAt: Date         // datum založení
    let note: String?           // popis, např. „Akcie a ETF“

    enum CodingKeys: String, CodingKey {
        case id = "id_portfolio"
        case userId = "user_id"
        case brokerId = "id_broker"
        case name
        case baseCurrency = "base_currency"
        case sortOrder = "sort_order"
        case createdAt = "created_at"
        case note
    }

    // Měny, které jde u účtu vybrat.
    static let currencies = ["CZK", "EUR", "USD", "GBP"]

    // Údaje do popisku pod názvem: broker (když se jmenuje jinak než účet), popis a měna.
    // Obrazovky k nim připojí datum („od 3. 2. 2022“, „založeno 3. 2. 2022“).
    func detailParts(broker: Broker?) -> [String] {
        var parts: [String] = []
        if let broker, broker.name != name {
            parts.append(broker.name)
        }
        if let note {
            parts.append(note)
        }
        parts.append(baseCurrency)
        return parts
    }
}

// Údaje pro založení nebo úpravu účtu. Nejsou tu id, user_id ani created_at,
// ty doplní databáze (user_id podle přihlášeného uživatele: default auth.uid()).
struct PortfolioInput: Encodable, Equatable {
    var name: String
    var brokerId: Int?
    var baseCurrency: String
    var note: String?

    enum CodingKeys: String, CodingKey {
        case name
        case brokerId = "id_broker"
        case baseCurrency = "base_currency"
        case note
    }

    // Vlastní převod do JSONu: prázdný broker a popis se musí poslat jako null.
    // Automaticky vytvořený převod by je vynechal a úprava by je v databázi nesmazala.
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(name, forKey: .name)
        try container.encode(brokerId, forKey: .brokerId)
        try container.encode(baseCurrency, forKey: .baseCurrency)
        try container.encode(note, forKey: .note)
    }
}
