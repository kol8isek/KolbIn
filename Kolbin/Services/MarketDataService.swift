import Foundation
import Observation
import Supabase

// Zdroj cen. Je schovaný za protokol, aby šel vyměnit (jiná tabulka, jiné rozhraní,
// ukázková data) bez úprav obrazovek a výpočtů.
protocol PriceProvider {
    // Poslední známá denní cena každého z aktiv. Aktivum bez ceny ve výsledku chybí.
    func latestPrices(for assetIds: [Int]) async throws -> [Int: PricePoint]
}

// Ceny ze společné mezipaměti na serveru (tabulka price_history), kterou plní
// serverová funkce prices. Nejdřív se čte tabulka (jeden dotaz pro všechna aktiva);
// funkce se volá jen pro aktiva, jejichž cena chybí, je testovací, nebo ji server
// naposledy stáhl před víc než 15 minutami.
struct SupabasePriceProvider: PriceProvider {
    // Jak daleko do minulosti se hledá poslední cena (přes víkendy a svátky).
    private let lookbackDays = 14
    // Jak dlouho je cena čerstvá (stejně jako ve funkci prices).
    static let freshMinutes: Double = 15

    func latestPrices(for assetIds: [Int]) async throws -> [Int: PricePoint] {
        guard !assetIds.isEmpty else { return [:] }
        var latest = try await pricesFromTable(for: assetIds)

        let now = Date()
        let staleIds = assetIds.filter { Self.needsUpdate(latest[$0], now: now) }
        guard !staleIds.isEmpty else { return latest }

        do {
            for price in try await pricesFromServer(for: staleIds) {
                latest[price.assetId] = price
            }
        } catch where !error.isCancellation {
            // Server ceny neobnovil (výpadek EODHD, vyčerpaný limit): zůstanou ceny
            // z tabulky, které už aplikace má. Zrušené načítání se předá dál.
        }
        return latest
    }

    // Potřebuje cena obnovit? Ano, když chybí, je testovací, nebo ji server stáhl
    // před víc než 15 minutami.
    static func needsUpdate(_ price: PricePoint?, now: Date) -> Bool {
        guard let price else { return true }
        let freshSince = now.addingTimeInterval(-freshMinutes * 60)
        return price.source == "test" || (price.fetchedAt ?? .distantPast) < freshSince
    }

    // Poslední cena každého aktiva z tabulky – jeden dotaz pro všechna aktiva.
    private func pricesFromTable(for assetIds: [Int]) async throws -> [Int: PricePoint] {
        let since = DateOnly.calendar.date(byAdding: .day, value: -lookbackDays, to: DateOnly.today) ?? DateOnly.today
        let rows: [PricePoint] = try await supabase.from("price_history")
            .select("id_asset, price_date, close_price, fetched_at, source")
            .in("id_asset", values: assetIds)
            .gte("price_date", value: DateOnly.string(from: since))
            .order("price_date", ascending: false)
            .execute()
            .value
        // Ke každému aktivu první (tedy nejnovější) cena.
        var latest: [Int: PricePoint] = [:]
        for row in rows where latest[row.assetId] == nil {
            latest[row.assetId] = row
        }
        return latest
    }

    // Serverová funkce prices stáhne chybějící ceny z EODHD a vrátí poslední ceny.
    private func pricesFromServer(for assetIds: [Int]) async throws -> [PricePoint] {
        struct Request: Encodable {
            let assetIds: [Int]
            enum CodingKeys: String, CodingKey { case assetIds = "asset_ids" }
        }
        struct Response: Decodable { let prices: [PricePoint] }
        let response: Response = try await supabase.functions.invoke(
            "prices", options: FunctionInvokeOptions(body: Request(assetIds: assetIds)))
        return response.prices
    }
}

// Tržní data pro výpočty: poslední ceny aktiv a kurzy ČNB.
// Načítá je na požádání obrazovka (Detail účtu) a pamatuje si je, dokud běží aplikace.
// V kroku 3.3 přibude kopie v telefonu (SwiftData).
@MainActor
@Observable
final class MarketDataService {
    private(set) var prices: [Int: PricePoint] = [:]
    private(set) var converter = CurrencyConverter(rates: [])
    private(set) var isLoading = false
    var loadError: String?

    private let priceProvider: PriceProvider
    // Všechny načtené kurzy (z nich se skládá converter).
    private var rates: [ExchangeRate] = []

    init(priceProvider: PriceProvider = SupabasePriceProvider()) {
        self.priceProvider = priceProvider
    }

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    init(prices: [PricePoint], rates: [ExchangeRate]) {
        self.priceProvider = SupabasePriceProvider()
        self.prices = Dictionary(uniqueKeysWithValues: prices.map { ($0.assetId, $0) })
        self.rates = rates
        self.converter = CurrencyConverter(rates: rates)
    }

    // Načte ceny aktiv a kurzy měn, které transakce potřebují. Ceny a kurzy jsou dva
    // dotazy a běží souběžně (async let).
    func load(for transactions: [Transaction], assets: [Int: Asset]) async {
        let assetIds = Array(Set(transactions.compactMap(\.assetId)))
        // Měny transakcí a měny aktiv; koruny se nepřepočítávají.
        let currencies = Set(transactions.map(\.currency) + assetIds.compactMap { assets[$0]?.currency })
            .subtracting(["CZK"])
        guard let earliest = transactions.map(\.tradeDate).min() else { return }

        isLoading = true
        loadError = nil
        do {
            async let loadedPrices = priceProvider.latestPrices(for: assetIds)
            async let loadedRates = Self.exchangeRates(for: Array(currencies), since: earliest)
            let newPrices = try await loadedPrices
            let newRates = try await loadedRates
            prices.merge(newPrices) { _, new in new }
            // Nové kurzy nahradí dříve načtené kurzy stejných měn.
            rates = rates.filter { !currencies.contains($0.currency) } + newRates
            converter = CurrencyConverter(rates: rates)
        } catch where error.isCancellation || Task.isCancelled {
            // Zrušené načítání není chyba – zůstanou dříve načtené ceny a kurzy.
        } catch {
            loadError = error is URLError
                ? "Nejste připojeni k internetu. Ceny a kurzy se nepodařilo načíst."
                : "Ceny a kurzy se nepodařilo načíst. Zkuste to prosím znovu."
        }
        isLoading = false
    }

    // Kurzy ČNB zadaných měn od daného dne do dneška.
    // Server vrací nejvýš 1000 řádků najednou, proto se kurzy načítají po stránkách,
    // dokud nepřijde neúplná stránka. Za rok jde zhruba o 250 kurzů jedné měny.
    private static func exchangeRates(for currencies: [String], since: Date) async throws -> [ExchangeRate] {
        guard !currencies.isEmpty else { return [] }
        // O 10 dní dřív, aby byl k dispozici i kurz před prvním obchodem (víkendy, svátky).
        let from = DateOnly.calendar.date(byAdding: .day, value: -10, to: since) ?? since
        let pageSize = 1000
        var all: [ExchangeRate] = []
        while true {
            let page: [ExchangeRate] = try await supabase.from("exchange_rate")
                .select("currency_code, rate_date, rate, amount")
                .in("currency_code", values: currencies)
                .gte("rate_date", value: DateOnly.string(from: from))
                .order("rate_date")
                .order("currency_code")
                .range(from: all.count, to: all.count + pageSize - 1)
                .execute()
                .value
            all += page
            if page.count < pageSize {
                return all
            }
        }
    }
}
