import Foundation

// Řádek tabulky watchlist – seznam sledovaných aktiv, např. „Technologie“.
// Hashable: seznam jde použít v sheet(item:) a jako hodnota čipu.
struct Watchlist: Codable, Identifiable, Hashable {
    let id: Int
    let userId: UUID
    let name: String        // název zadaný uživatelem, u jednoho uživatele jedinečný
    let sortOrder: Int      // pořadí v přehledu
    let createdAt: Date     // datum založení

    enum CodingKeys: String, CodingKey {
        case id = "id_watchlist"
        case userId = "user_id"
        case name
        case sortOrder = "sort_order"
        case createdAt = "created_at"
    }
}

// Řádek tabulky watchlist_item – aktivum v seznamu. Řádek na aktivum jen odkazuje
// (id_asset), takže stejné aktivum ve dvou seznamech jsou dva řádky tady, ale pořád
// jedno aktivum v tabulce asset. V jednom seznamu je aktivum nejvýš jednou: primární
// klíč je dvojice seznam + aktivum.
struct WatchlistItem: Codable, Hashable {
    let watchlistId: Int
    let assetId: Int
    let sortOrder: Int      // pořadí v seznamu (aplikace zatím řadí podle nabídky Řazení)
    let addedAt: Date       // kdy uživatel aktivum do seznamu přidal

    enum CodingKeys: String, CodingKey {
        case watchlistId = "id_watchlist"
        case assetId = "id_asset"
        case sortOrder = "sort_order"
        case addedAt = "added_at"
    }
}

// Údaje pro založení nebo přejmenování seznamu. Nejsou tu id, user_id ani created_at,
// ty doplní databáze (user_id podle přihlášeného uživatele: default auth.uid()).
struct WatchlistInput: Encodable, Equatable {
    var name: String
}

// Údaje pro přidání aktiva do seznamu. Pořadí a datum přidání doplní databáze.
struct WatchlistItemInput: Encodable {
    let watchlistId: Int
    let assetId: Int

    enum CodingKeys: String, CodingKey {
        case watchlistId = "id_watchlist"
        case assetId = "id_asset"
    }
}
