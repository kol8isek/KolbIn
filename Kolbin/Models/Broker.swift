import Foundation

// Řádek tabulky broker – číselník brokerů. Plní ho autor aplikace, uživatel ho jen čte.
// CodingKeys převádí názvy sloupců z databáze (snake_case) na názvy ve Swiftu.
struct Broker: Codable, Identifiable, Hashable {
    let id: Int
    let name: String            // např. „XTB“ nebo „Trading 212“
    let apiSupported: Bool      // jde napojit přes rozhraní brokera (funkce 16)

    enum CodingKeys: String, CodingKey {
        case id = "id_broker"
        case name
        case apiSupported = "api_supported"
    }
}
