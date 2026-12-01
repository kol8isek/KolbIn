import Foundation
import Supabase

// Hledání aktiv. Služba nemá žádný stav, jen posílá dotazy, proto je to enum se
// statickými funkcemi (nevytváří se z ní objekt).
//   search            – v číselníku aktiv (tabulka asset), rychlé a bez limitu
//   searchExchanges   – na burzách přes serverovou funkci asset-search, když aktivum
//                       v tabulce ještě není (počítá se do denního limitu)
//   add               – vybrané aktivum z burzy přidá funkce asset-search do tabulky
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

    // MARK: - Hledání na burzách (serverová funkce asset-search)

    // Tělo požadavku a odpovědi funkce asset-search.
    private struct SearchRequest: Encodable { let query: String }
    private struct SearchResponse: Decodable { let results: [ExchangeSearchResult] }
    private struct AddRequest: Encodable {
        let add: Listing
        struct Listing: Encodable { let code: String; let exchange: String }
    }
    private struct AddResponse: Decodable { let asset: Asset }

    // Najde aktiva na burzách. Nic se neukládá, jen se vrátí seznam.
    static func searchExchanges(_ text: String) async throws -> [ExchangeSearchResult] {
        do {
            let response: SearchResponse = try await supabase.functions.invoke(
                "asset-search", options: FunctionInvokeOptions(body: SearchRequest(query: text)))
            return response.results
        } catch {
            throw AssetSearchError(error)
        }
    }

    // Přidá aktivum z burzy do společného seznamu (nebo vrátí to, které tam už je).
    static func add(_ result: ExchangeSearchResult) async throws -> Asset {
        do {
            let request = AddRequest(add: .init(code: result.code, exchange: result.exchange))
            // Aktivum obsahuje datum (created_at) ve formátu databáze, proto se odpověď
            // čte stejným převodem dat, jaký knihovna používá pro tabulky.
            let response: AddResponse = try await supabase.functions.invoke(
                "asset-search", options: FunctionInvokeOptions(body: request),
                decoder: PostgrestClient.Configuration.jsonDecoder)
            return response.asset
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
    case offline            // chyba sítě
    case server(String)     // česká hláška ze serverové funkce (např. vyčerpaný limit)
    case unknown            // cokoli jiného

    init(_ error: Error) {
        if error is URLError {
            self = .offline
        } else if let message = serverMessage(from: error) {
            self = .server(message)
        } else {
            self = .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .server(let message): return message
        case .unknown: return "Hledání se nepovedlo. Zkuste to prosím znovu."
        }
    }
}

// Česká hláška, kterou serverová funkce poslala v chybové odpovědi ({"error": "…"}),
// nebo nil, když to není chyba serverové funkce.
func serverMessage(from error: Error) -> String? {
    guard case FunctionsError.httpError(_, let data) = error else { return nil }
    struct Body: Decodable { let error: String }
    return (try? JSONDecoder().decode(Body.self, from: data))?.error
}
