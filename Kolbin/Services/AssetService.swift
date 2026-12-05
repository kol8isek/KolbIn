import Foundation
import Supabase

// Hledání aktiv. Služba nemá žádný stav, jen posílá dotazy, proto je to enum se
// statickými funkcemi (nevytváří se z ní objekt).
//   search            – v číselníku aktiv (databázová funkce search_assets), rychlé a bez limitu
//   searchExchanges   – na burzách přes serverovou funkci asset-search, když aktivum
//                       v tabulce ještě není (počítá se do denního limitu)
//   add               – vybrané aktivum z burzy přidá funkce asset-search do tabulky
//   quotes            – ceny nalezených aktiv v korunách a jejich změna za den
enum AssetService {
    // Najde aktiva, která mají text kdekoli v názvu, nebo jím začíná ticker či ISIN.
    // Hledá databázová funkce search_assets (supabase/sql/005): nerozlišuje diakritiku
    // („cez“ najde „ČEZ“), přesný ticker dá nahoru a vrátí nejvýš 50 aktiv.
    // text má projít funkcí searchText(from:).
    static func search(_ text: String) async throws -> [Asset] {
        do {
            let assets: [Asset] = try await supabase
                .rpc("search_assets", params: ["p_query": text])
                .execute()
                .value
            return sortedByRelevance(assets, for: text)
        } catch {
            throw AssetSearchError(error)
        }
    }

    // MARK: - Ceny ve výsledcích hledání

    // Poslední ceny aktiv v korunách a jejich změna proti předchozímu dni. Pro všechny
    // výsledky najednou jen dva dotazy: ceny z tabulky price_history a kurzy ČNB.
    // Ceny jsou jen u aktiv, která už někdo v aplikaci drží (tabulku plní funkce prices).
    // Serverová funkce se kvůli hledání nevolá – ubírala by z denního limitu EODHD.
    static func quotes(for assets: [Asset]) async throws -> [Int: SearchQuote] {
        guard !assets.isEmpty else { return [:] }
        let since = DateOnly.calendar.date(byAdding: .day, value: -14, to: DateOnly.today) ?? DateOnly.today
        let currencies = Set(assets.map { CurrencyConverter.cnbCurrency(for: $0.currency) }).subtracting(["CZK"])

        // async let: oba dotazy běží zároveň.
        async let priceRows: [PricePoint] = supabase.from("price_history")
            .select("id_asset, price_date, close_price, fetched_at, source")
            .in("id_asset", values: assets.map(\.id))
            .gte("price_date", value: DateOnly.string(from: since))
            .order("price_date", ascending: false)
            .execute()
            .value
        async let rateRows = recentRates(for: Array(currencies), since: since)

        let converter = CurrencyConverter(rates: try await rateRows)
        // Ke každému aktivu dvě nejnovější ceny (řádky jsou od nejnovějšího dne).
        var latestTwo: [Int: [PricePoint]] = [:]
        for row in try await priceRows where (latestTwo[row.assetId]?.count ?? 0) < 2 {
            latestTwo[row.assetId, default: []].append(row)
        }

        var quotes: [Int: SearchQuote] = [:]
        for asset in assets {
            guard let rows = latestTwo[asset.id], let latest = rows.first,
                  let czk = converter.czk(latest.closePrice, currency: asset.currency, on: latest.priceDate) else {
                continue
            }
            // Změna = (poslední cena − předchozí) / předchozí.
            var change: Decimal?
            if rows.count == 2, rows[1].closePrice > 0 {
                change = (latest.closePrice - rows[1].closePrice) / rows[1].closePrice
            }
            quotes[asset.id] = SearchQuote(czkPrice: czk, change: change)
        }
        return quotes
    }

    // Kurzy ČNB zadaných měn za posledních pár týdnů (o týden víc než ceny, aby byl
    // kurz i k nejstarší ceně po víkendu). Bez měn se na server nic neposílá.
    private static func recentRates(for currencies: [String], since: Date) async throws -> [ExchangeRate] {
        guard !currencies.isEmpty else { return [] }
        let from = DateOnly.calendar.date(byAdding: .day, value: -7, to: since) ?? since
        return try await supabase.from("exchange_rate")
            .select("currency_code, rate_date, rate, amount")
            .in("currency_code", values: currencies)
            .gte("rate_date", value: DateOnly.string(from: from))
            .order("rate_date")
            .execute()
            .value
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

    // Upraví text z hledacího pole: odstraní mezery na krajích a znaky, které v názvu,
    // tickeru ani ISINu nebývají (čárka, závorky, uvozovky, dvojtečka, * a %).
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
    // Databáze řadí stejně; tady se navíc pozná zkrácený ticker kryptoměn („BTC“).
    static func sortedByRelevance(_ assets: [Asset], for text: String) -> [Asset] {
        // Malá písmena bez diakritiky, stejně jako hledá databáze („cez“ = „ČEZ“).
        func normalized(_ value: String) -> String {
            value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        }
        let query = normalized(text)

        func rank(_ asset: Asset) -> Int {
            let symbol = normalized(asset.symbol)
            if symbol == query || normalized(asset.displaySymbol) == query || asset.isin.map(normalized) == query {
                return 0
            }
            if symbol.hasPrefix(query) {
                return 1
            }
            if normalized(asset.name).hasPrefix(query) {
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

// Cena aktiva ve výsledcích hledání.
struct SearchQuote {
    let czkPrice: Decimal   // poslední cena v korunách
    let change: Decimal?    // změna za den jako podíl (0,024 = 2,4 %), nil = předchozí cena chybí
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
