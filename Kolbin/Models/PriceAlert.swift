import Foundation

// Řádek tabulky price_alert – cenové upozornění (funkce 10), např. „pošli notifikaci,
// až cena Applu vzroste nad 5 700 Kč“. Upozornění je uložené na serveru, aby se po
// přihlášení na jiném telefonu neztratilo. Vyhodnocuje ho telefon podle cen ze serveru.
//
// Stavy upozornění:
//   čeká      is_active = true,  triggered_at = nil   – zapnuté, cena cíle ještě nedosáhla
//   vypnuté   is_active = false, triggered_at = nil   – uživatel ho vypnul přepínačem
//   splněné   is_active = false, triggered_at = čas   – notifikace odešla, už se neopakuje
struct PriceAlert: Codable, Identifiable, Hashable {
    let id: Int
    let assetId: Int
    let targetPrice: Decimal      // cílová cena v měně currency
    let currency: String          // měna cílové ceny: CZK, nebo měna aktiva
    let direction: AlertDirection
    let isActive: Bool            // zapnuté přepínačem
    let createdAt: Date
    let triggeredAt: Date?        // kdy se upozornění splnilo; nil = ještě ne

    enum CodingKeys: String, CodingKey {
        case id = "id_price_alert"
        case assetId = "id_asset"
        case targetPrice = "target_price"
        case currency
        case direction
        case isActive = "is_active"
        case createdAt = "created_at"
        case triggeredAt = "triggered_at"
    }

    // Splnilo se upozornění (a už se nebude opakovat)?
    var isTriggered: Bool {
        triggeredAt != nil
    }

    // Čeká upozornění na cenu (je zapnuté a ještě se nesplnilo)? Jen taková se kontrolují.
    var isWaiting: Bool {
        isActive && !isTriggered
    }
}

// Směr upozornění – výčet alert_direction v databázi. Hodnoty above a below jsou
// zároveň texty v databázi (rawValue). SegmentOption: směr se vybírá přepínačem
// v Novém upozornění.
enum AlertDirection: String, Codable, SegmentOption {
    case above, below

    // Popisek na přepínači.
    var title: String {
        switch self {
        case .above: return "Cena vzroste nad"
        case .below: return "Cena klesne pod"
        }
    }

    // Začátek podmínky na kartě upozornění: „Když cena vzroste nad 4 300 Kč“.
    var conditionTitle: String {
        switch self {
        case .above: return "Když cena vzroste nad"
        case .below: return "Když cena klesne pod"
        }
    }

    // Krátká podmínka u splněného upozornění: „Pod 6 000 Kč“.
    var shortTitle: String {
        switch self {
        case .above: return "Nad"
        case .below: return "Pod"
        }
    }

    // Splněná podmínka v notifikaci: „Cena vzrostla nad 4 300 Kč.“
    var metTitle: String {
        switch self {
        case .above: return "Cena vzrostla nad"
        case .below: return "Cena klesla pod"
        }
    }
}

// Údaje pro založení upozornění. Nejsou tu id, user_id, is_active (výchozí true),
// created_at ani triggered_at – ty doplní databáze.
struct PriceAlertInput: Encodable, Equatable {
    let assetId: Int
    let targetPrice: Decimal
    let currency: String
    let direction: AlertDirection

    enum CodingKeys: String, CodingKey {
        case assetId = "id_asset"
        case targetPrice = "target_price"
        case currency
        case direction
    }
}

// Zapnutí nebo vypnutí upozornění přepínačem.
struct PriceAlertSwitch: Encodable {
    let isActive: Bool

    enum CodingKeys: String, CodingKey {
        case isActive = "is_active"
    }
}

// Označení splněného upozornění: vypne se a dostane čas splnění, takže se už nezopakuje.
struct PriceAlertTriggered: Encodable {
    let isActive: Bool
    let triggeredAt: Date

    enum CodingKeys: String, CodingKey {
        case isActive = "is_active"
        case triggeredAt = "triggered_at"
    }
}
