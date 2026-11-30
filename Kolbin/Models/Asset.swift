import Foundation

// Řádek tabulky asset – společný seznam aktiv (akcie, ETF, kryptoměny, fondy).
// Aktivum se pozná podle ISINu, kryptoměna (ta ISIN nemá) podle symbolu a burzy.
// Aplikace aktiva jen čte, nová vkládá serverová funkce asset-search (krok 3.2).
struct Asset: Codable, Identifiable, Hashable {
    let id: Int
    let isin: String?           // mezinárodní kód cenného papíru, např. „US0378331005“
    let symbol: String          // ticker, např. „AAPL“, u kryptoměn „BTC-USD“
    let name: String
    let assetType: AssetType
    let currency: String        // měna, ve které se aktivum oceňuje
    let exchange: String?       // kód burzy podle EODHD, např. „US“, „XETRA“, „PR“, „CC“
    let figi: String?           // identifikátor z OpenFIGI (doplní krok 3.2)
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
}
