import Foundation

// Řádek tabulky asset – společný seznam aktiv (akcie, ETF, kryptoměny, fondy).
// Aktivum se pozná podle ISINu, kryptoměna (ta ISIN nemá) podle symbolu a burzy.
// Aplikace aktiva jen čte, nová vkládá serverová funkce asset-search.
struct Asset: Codable, Identifiable, Hashable {
    let id: Int
    let isin: String?           // mezinárodní kód cenného papíru, např. „US0378331005“
    let symbol: String          // ticker, např. „AAPL“, u kryptoměn „BTC-USD“
    let name: String
    let assetType: AssetType
    let currency: String        // měna, ve které se aktivum oceňuje
    let exchange: String?       // kód burzy podle EODHD, např. „US“, „XETRA“, „PR“, „CC“
    let figi: String?           // identifikátor z OpenFIGI (doplňuje funkce asset-search)
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id = "id_asset"
        case isin
        case symbol
        case name
        case assetType = "asset_type"
        case currency
        case exchange
        case figi
        case createdAt = "created_at"
    }

    // Jednotka množství: u kryptoměny ticker („0,004 BTC“), jinak kusy („12 ks“).
    var quantityUnit: String {
        assetType == .crypto ? displaySymbol : "ks"
    }

    // Ticker pro zobrazení. Kryptoměna má v symbolu i měnu („BTC-USD“), ukáže se jen „BTC“.
    var displaySymbol: String {
        guard assetType == .crypto, let dash = symbol.firstIndex(of: "-") else {
            return symbol
        }
        return String(symbol[..<dash])
    }
}

// Aktivum nalezené na burze přes serverovou funkci asset-search. Ještě není v tabulce
// asset – přidá se tam, až ho uživatel vybere (AssetService.add).
struct ExchangeSearchResult: Decodable, Identifiable, Hashable {
    let code: String            // ticker na burze, např. „NVDA“
    let exchange: String        // kód burzy podle EODHD, např. „US“
    let name: String
    let assetType: AssetType
    let currency: String
    let isin: String?

    var id: String { "\(code).\(exchange)" }

    enum CodingKeys: String, CodingKey {
        case code, exchange, name, currency, isin
        case assetType = "asset_type"
    }
}

// Typ aktiva – výčet asset_type v databázi.
enum AssetType: String, Codable {
    case stock, etf, crypto, fund

    // Český název pro obrazovky.
    var title: String {
        switch self {
        case .stock: return "Akcie"
        case .etf: return "ETF"
        case .crypto: return "Kryptoměna"
        case .fund: return "Fond"
        }
    }

    // Název skupiny ve Složení portfolia („Krypto“ jako ve Figmě).
    var groupTitle: String {
        switch self {
        case .stock: return "Akcie"
        case .etf: return "ETF"
        case .crypto: return "Krypto"
        case .fund: return "Fondy"
        }
    }
}
