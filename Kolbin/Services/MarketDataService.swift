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
//
// Odkud se berou (krok 3.3):
//   1. z telefonu (MarketDataCache) – hned a bez sítě, takže se obrazovka ukáže okamžitě,
//   2. ze serveru – jen ceny, na které se telefon neptal posledních 15 minut, a kurzy,
//      které v telefonu chybí (nejvýš jednou za hodinu se zkontrolují nové),
//   3. ze serverové funkce prices – rozhoduje SupabasePriceProvider, když chybí i na serveru.
// Opakované otevření obrazovky do 15 minut tak na server nic neposílá.
@MainActor
@Observable
final class MarketDataService {
    private(set) var prices: [Int: PricePoint] = [:]
    private(set) var converter = CurrencyConverter(rates: [])
    private(set) var isLoading = false
    var loadError: String?

    private let priceProvider: PriceProvider
    private let cache: MarketDataCache

    // Jak často se kontrolují nové kurzy ČNB (vyhlašují se jednou denně).
    static let ratesCheckInterval: TimeInterval = 60 * 60

    init(priceProvider: PriceProvider = SupabasePriceProvider(), cache: MarketDataCache = .shared) {
        self.priceProvider = priceProvider
        self.cache = cache
    }

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    init(prices: [PricePoint], rates: [ExchangeRate]) {
        self.priceProvider = SupabasePriceProvider()
        self.cache = MarketDataCache(inMemory: true)
        self.prices = Dictionary(uniqueKeysWithValues: prices.map { ($0.assetId, $0) })
        self.converter = CurrencyConverter(rates: rates)
    }

    // Načte ceny aktiv a kurzy měn pro všechny transakce uživatele.
    // force: obnovení stažením dolů – zeptá se serveru i na data, která telefon má čerstvá.
    func load(for transactions: [Transaction], assets: [Int: Asset], force: Bool = false) async {
        let assetIds = Array(Set(transactions.compactMap(\.assetId))).sorted()
        // Měny transakcí a měny aktiv; koruny se nepřepočítávají. GBX (pence) se počítá přes libru.
        var currencies = Set(transactions.map(\.currency) + assetIds.compactMap { assets[$0]?.currency })
        if currencies.contains("GBX") {
            currencies.insert("GBP")
        }
        currencies.subtract(["CZK", "GBX"])
        guard let firstTrade = transactions.map(\.tradeDate).min() else { return }
        let ratesFrom = Self.firstNeededRateDate(firstTrade: firstTrade)

        // 1. Telefon: ukázat hned, co je uložené. Ceny aktiv, která už uživatel nemá, pryč.
        cache.deletePrices(exceptFor: Set(assetIds))
        showCached(assetIds: assetIds, currencies: Array(currencies), ratesFrom: ratesFrom)

        // 2. Co chybí nebo je staré, se doptá serveru.
        let now = Date()
        let cachedPrices = cache.latestPrices(for: assetIds)
        let staleIds = force ? assetIds : assetIds.filter {
            Self.needsPriceCheck(checkedAt: cachedPrices[$0]?.checkedAt, now: now)
        }
        var coverage: [String: (first: Date, last: Date)] = [:]
        for currency in currencies {
            coverage[currency] = cache.rateCoverage(for: currency)
        }
        let ratesFetchFrom = Self.ratesFetchStart(currencies: currencies, firstTrade: firstTrade,
                                                  coverage: coverage,
                                                  checkedAt: force ? nil : cache.ratesCheckedAt, now: now)
        guard !staleIds.isEmpty || ratesFetchFrom != nil else { return }

        isLoading = true
        loadError = nil
        do {
            async let loadedPrices = fetchPrices(staleIds)
            async let loadedRates = Self.exchangeRates(for: Array(currencies), from: ratesFetchFrom)
            let newPrices = try await loadedPrices
            let newRates = try await loadedRates
            cache.savePrices(Array(newPrices.values), checkedAt: now)
            if ratesFetchFrom != nil {
                cache.saveRates(newRates)
                cache.ratesCheckedAt = now
            }
            showCached(assetIds: assetIds, currencies: Array(currencies), ratesFrom: ratesFrom)
        } catch where error.isCancellation || Task.isCancelled {
            // Zrušené načítání není chyba – zůstanou data z telefonu.
        } catch {
            loadError = error is URLError
                ? "Nejste připojeni k internetu. Ukazujeme naposledy uložené ceny a kurzy."
                : "Ceny a kurzy se nepodařilo načíst. Zkuste to prosím znovu."
        }
        isLoading = false
    }

    // Ceny a kurzy z telefonu do paměti (z nich počítají obrazovky).
    private func showCached(assetIds: [Int], currencies: [String], ratesFrom: Date) {
        prices = cache.latestPrices(for: assetIds).mapValues(\.price)
        converter = CurrencyConverter(rates: cache.rates(for: currencies, from: ratesFrom))
    }

    private func fetchPrices(_ assetIds: [Int]) async throws -> [Int: PricePoint] {
        guard !assetIds.isEmpty else { return [:] }
        return try await priceProvider.latestPrices(for: assetIds)
    }

    // MARK: - Rozhodování, co stáhnout (statické, aby šlo otestovat)

    // Od kdy jsou potřeba kurzy: o 10 dní dřív než první obchod, aby byl k dispozici
    // i kurz před ním (víkendy, svátky).
    static func firstNeededRateDate(firstTrade: Date) -> Date {
        DateOnly.calendar.date(byAdding: .day, value: -10, to: firstTrade) ?? firstTrade
    }

    // Má se telefon zeptat serveru na cenu? Ano, když ji nemá, nebo se ptal před víc
    // než 15 minutami.
    static func needsPriceCheck(checkedAt: Date?, now: Date) -> Bool {
        guard let checkedAt else { return true }
        return now.timeIntervalSince(checkedAt) >= SupabasePriceProvider.freshMinutes * 60
    }

    // Od kdy stáhnout kurzy ze serveru, nebo nil, když telefon má, co potřebuje.
    //   - měna v telefonu chybí, nebo nemá kurz z doby prvního obchodu → všechno od začátku,
    //   - jinak nejvýš jednou za hodinu jen dny po posledním uloženém kurzu.
    static func ratesFetchStart(currencies: Set<String>, firstTrade: Date,
                                coverage: [String: (first: Date, last: Date)],
                                checkedAt: Date?, now: Date) -> Date? {
        guard !currencies.isEmpty else { return nil }
        let complete = currencies.allSatisfy { currency in
            guard let range = coverage[currency] else { return false }
            return range.first <= firstTrade
        }
        guard complete else { return firstNeededRateDate(firstTrade: firstTrade) }

        if let checkedAt, now.timeIntervalSince(checkedAt) < ratesCheckInterval {
            return nil
        }
        // Den po nejstarším „posledním kurzu“ ze všech měn; dnešek už novější kurz nemá.
        guard let oldestLast = currencies.compactMap({ coverage[$0]?.last }).min(),
              let nextDay = DateOnly.calendar.date(byAdding: .day, value: 1, to: oldestLast),
              nextDay <= DateOnly.today else { return nil }
        return nextDay
    }

    // Kurzy ČNB zadaných měn od daného dne do dneška (from nil = nic nestahovat).
    // Server vrací nejvýš 1000 řádků najednou, proto se kurzy načítají po stránkách,
    // dokud nepřijde neúplná stránka. Za rok jde zhruba o 250 kurzů jedné měny.
    private static func exchangeRates(for currencies: [String], from: Date?) async throws -> [ExchangeRate] {
        guard let from, !currencies.isEmpty else { return [] }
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
