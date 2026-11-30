import Foundation
import Supabase

// Hledání v číselníku aktiv (tabulka asset). Služba nemá žádný stav, jen posílá
// dotazy, proto je to enum se statickými funkcemi (nevytváří se z ní objekt).
// V kroku 3.2 přibude hledání přes serverovou funkci asset-search, když aktivum
// v tabulce ještě není.
enum AssetService {
    // Kolik výsledků se načte najednou.
    static let resultLimit = 50

    // Najde aktiva, která mají text kdekoli v názvu, nebo jím začíná ticker či ISIN.
    // text musí projít funkcí searchText(from:), jinak by mohl dotaz rozbít.
    static func search(_ text: String) async throws -> [Asset] {
        do {
            let assets: [Asset] = try await supabase.from("asset")
                .select()
                // or: stačí, když platí jedna z podmínek. ilike nerozlišuje velká a malá
                // písmena, * znamená „cokoli“ (jako % u LIKE v SQL).
                .or("name.ilike.*\(text)*,symbol.ilike.\(text)*,isin.ilike.\(text)*")
                .order("name")
                .limit(resultLimit)
                .execute()
                .value
            return sortedByRelevance(assets, for: text)
        } catch {
            throw AssetSearchError(error)
        }
    }

    // Upraví text z hledacího pole: odstraní mezery na krajích a znaky, které mají
    // v dotazu na databázi zvláštní význam (čárka, závorky, uvozovky, dvojtečka, * a %).
    // Vrátí nil, když nic nezbude – pak se nehledá.
    static func searchText(from input: String) -> String? {
        let reserved: Set<Character> = [",", "(", ")", "\"", ":", "*", "%", "\\"]
        let cleaned = String(input.filter { !reserved.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    // Seřadí výsledky tak, aby nahoře byla nejlepší shoda: přesný ticker nebo ISIN,
    // pak ticker začínající textem, pak název začínající textem, nakonec ostatní.
    // Ve stejné skupině zůstává pořadí podle názvu, jak přišlo z databáze.
    static func sortedByRelevance(_ assets: [Asset], for text: String) -> [Asset] {
        let query = text.lowercased()

        func rank(_ asset: Asset) -> Int {
            let symbol = asset.symbol.lowercased()
            if symbol == query || asset.displaySymbol.lowercased() == query || asset.isin?.lowercased() == query {
                return 0
            }
            if symbol.hasPrefix(query) {
                return 1
            }
            if asset.name.lowercased().hasPrefix(query) {
                return 2
            }
            return 3
        }

        // enumerated() přidá ke každému aktivu jeho původní pořadí (offset),
        // podle kterého se rozhoduje při stejné skupině.
        return assets.enumerated()
            .sorted { first, second in
                let firstRank = rank(first.element)
                let secondRank = rank(second.element)
                return firstRank != secondRank ? firstRank < secondRank : first.offset < second.offset
            }
            .map(\.element)
    }
}

// Chyby při hledání, každá se srozumitelnou českou hláškou.
enum AssetSearchError: LocalizedError {
    case offline   // chyba sítě
    case unknown   // cokoli jiného

    init(_ error: Error) {
        self = error is URLError ? .offline : .unknown
    }

    var errorDescription: String? {
        switch self {
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .unknown: return "Hledání se nepovedlo. Zkuste to prosím znovu."
        }
    }
}
