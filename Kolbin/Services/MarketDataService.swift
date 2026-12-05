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
    // Kolik aktiv vezme funkce prices najednou (tam MAX_ASSETS).
    private let maxAssetsPerRequest = 50

    func latestPrices(for assetIds: [Int]) async throws -> [Int: PricePoint] {
        guard !assetIds.isEmpty else { return [:] }
        var latest = try await pricesFromTable(for: assetIds)

        let now = Date()
        let staleIds = assetIds.filter { Self.needsUpdate(latest[$0], now: now) }
        guard !staleIds.isEmpty else { return latest }

        do {
            for start in stride(from: 0, to: staleIds.count, by: maxAssetsPerRequest) {
                let batch = Array(staleIds.dropFirst(start).prefix(maxAssetsPerRequest))
                for price in try await pricesFromServer(for: batch) {
                    latest[price.assetId] = price
                }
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
    var loadError: String?

    // Kolik načítání ze serveru právě běží. Nové může začít, než předchozí skončí,
    // proto počet – s jedním Bool by první dokončené schovalo kolečko i tomu druhému.
    private var runningLoads = 0
    var isLoading: Bool { runningLoads > 0 }

    private let priceProvider: PriceProvider
    private let cache: MarketDataCache

    // Na co se aplikace od spuštění už ptala. Aktivum bez ceny a kurzy, které server nemá
    // (obchod před rokem 2020), se v telefonu nikdy neobjeví – bez téhle paměti by se
    // na ně ptala při každém otevření obrazovky.
    private var pricesAskedAt: [Int: Date] = [:]        // aktivum → kdy naposledy
    private var ratesFetchedFrom: [String: Date] = [:]  // měna → od kterého dne se stahovala

    // Jak často se kontrolují nové kurzy ČNB (vyhlašují se jednou denně).
    static let ratesCheckInterval: TimeInterval = 60 * 60

    // cache nil = společný sklad v telefonu (testy si předají vlastní, jen v paměti).
    init(priceProvider: PriceProvider = SupabasePriceProvider(), cache: MarketDataCache? = nil) {
        self.priceProvider = priceProvider
        self.cache = cache ?? .shared
    }

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    init(prices: [PricePoint], rates: [ExchangeRate]) {
        self.priceProvider = SupabasePriceProvider()
        self.cache = MarketDataCache(inMemory: true)
        self.prices = Dictionary(uniqueKeysWithValues: prices.map { ($0.assetId, $0) })
        self.converter = CurrencyConverter(rates: rates)
        // Data musí být i ve skladu: load() čte z něj a prázdný sklad by je přepsal.
        cache.savePrices(prices, checkedAt: Date())
        cache.saveRates(rates)
        cache.ratesCheckedAt = Date()
    }

    // Načte ceny aktiv a kurzy měn pro všechny transakce uživatele.
    // force: obnovení stažením dolů – zeptá se serveru i na data, která telefon má čerstvá.
    func load(for transactions: [Transaction], assets: [Int: Asset], force: Bool = false) async {
        let assetIds = Array(Set(transactions.compactMap(\.assetId))).sorted()
        // Kurzy měn transakcí a měn aktiv; koruny se nepřepočítávají a setiny měn
        // (GBX – pence) se počítají přes hlavní měnu (GBP).
        let allCurrencies = transactions.map(\.currency) + assetIds.compactMap { assets[$0]?.currency }
        var currencies = Set(allCurrencies.map(CurrencyConverter.cnbCurrency(for:)))
        currencies.remove("CZK")
        let currencyList = Array(currencies)
        guard let firstTrade = transactions.map(\.tradeDate).min() else { return }
        let ratesFrom = Self.firstNeededRateDate(firstTrade: firstTrade)

        // 1. Telefon: ukázat hned, co je uložené. Ceny aktiv, která už uživatel nemá, pryč.
        cache.deletePrices(exceptFor: Set(assetIds))
        showCached(assetIds: assetIds, currencies: currencyList, ratesFrom: ratesFrom)

        // 2. Co chybí nebo je staré, se doptá serveru.
        let now = Date()
        loadError = nil
        let cachedPrices = cache.latestPrices(for: assetIds)
        let staleIds = force ? assetIds : assetIds.filter { id in
            // Kdy se aplikace ptala naposledy, i když server cenu neměl.
            let lastAsked = [cachedPrices[id]?.checkedAt, pricesAskedAt[id]].compactMap { $0 }.max()
            return Self.needsPriceCheck(checkedAt: lastAsked, now: now)
        }
        var coverage: [String: (first: Date, last: Date)] = [:]
        for currency in currencies {
            coverage[currency] = cache.rateCoverage(for: currency)
        }
        // Obnovení stažením dolů zkusí znovu i kurzy, které server předtím neměl.
        let ratesFetchFrom = Self.ratesFetchStart(currencies: currencies, firstTrade: firstTrade,
                                                  coverage: coverage,
                                                  fetchedFrom: force ? [:] : ratesFetchedFrom,
                                                  checkedAt: force ? nil : cache.ratesCheckedAt, now: now)
        guard !staleIds.isEmpty || ratesFetchFrom != nil else { return }

        runningLoads += 1
        defer { runningLoads -= 1 }
        do {
            async let loadedPrices = fetchPrices(staleIds)
            async let loadedRates = Self.exchangeRates(for: currencyList, from: ratesFetchFrom)
            let newPrices = try await loadedPrices
            let newRates = try await loadedRates
            cache.savePrices(Array(newPrices.values), checkedAt: now)
            for id in staleIds {
                pricesAskedAt[id] = now
            }
            if let ratesFetchFrom {
                cache.saveRates(newRates)
                cache.ratesCheckedAt = now
                for currency in currencies {
                    ratesFetchedFrom[currency] = min(ratesFetchedFrom[currency] ?? ratesFetchFrom, ratesFetchFrom)
                }
            }
            showCached(assetIds: assetIds, currencies: currencyList, ratesFrom: ratesFrom)
        } catch where error.isCancellation || Task.isCancelled {
            // Zrušené načítání není chyba – zůstanou data z telefonu.
        } catch {
            loadError = error is URLError
                ? "Nejste připojeni k internetu. Ukazujeme naposledy uložené ceny a kurzy."
                : "Ceny a kurzy se nepodařilo načíst. Zkuste to prosím znovu."
        }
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

    // MARK: - Kurz pro formulář transakce

    // Kurz ČNB platný v daný den (karta „Kurz ČNB k …“ ve formuláři transakce), nebo nil,
    // když žádný není. U setin měny (GBX) vrátí kurz hlavní měny (GBP).
    // Nejdřív se hledá v kurzech, které aplikace už má. Když tam není (měna, kterou
    // uživatel zatím nemá, nebo starší den), zeptá se jedním dotazem serveru.
    func rate(for currency: String, on date: Date) async -> ExchangeRate? {
        let cnbCurrency = CurrencyConverter.cnbCurrency(for: currency)
        let known = converter.rate(for: cnbCurrency, on: date)
        // Kurz z posledního týdne před tím dnem stačí (víkend, svátky). Starší by mohl
        // znamenat, že novější kurzy aplikace ještě nestáhla.
        if let known, let weekBefore = DateOnly.calendar.date(byAdding: .day, value: -7, to: date),
           known.rateDate > weekBefore {
            return known
        }
        let rows: [ExchangeRate]? = try? await supabase.from("exchange_rate")
            .select("currency_code, rate_date, rate, amount")
            .eq("currency_code", value: cnbCurrency)
            .lte("rate_date", value: DateOnly.string(from: date))
            .order("rate_date", ascending: false)
            .limit(1)
            .execute()
            .value
        // Bez internetu zůstane aspoň starší kurz z aplikace.
        return rows?.first ?? known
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
    //   - měna v telefonu chybí, nebo nemá kurz z doby prvního obchodu → všechno od začátku;
    //     jen jednou za spuštění aplikace (fetchedFrom), když je server vůbec nemá,
    //   - jinak nejvýš jednou za hodinu jen dny po posledním uloženém kurzu.
    static func ratesFetchStart(currencies: Set<String>, firstTrade: Date,
                                coverage: [String: (first: Date, last: Date)],
                                fetchedFrom: [String: Date] = [:],
                                checkedAt: Date?, now: Date) -> Date? {
        guard !currencies.isEmpty else { return nil }
        let start = firstNeededRateDate(firstTrade: firstTrade)
        let complete = currencies.allSatisfy { currency in
            if let range = coverage[currency], range.first <= firstTrade {
                return true
            }
            // Stahovalo se už od začátku a starší kurzy server nemá.
            if let from = fetchedFrom[currency], from <= start {
                return true
            }
            return false
        }
        guard complete else { return start }

        if let checkedAt, now.timeIntervalSince(checkedAt) < ratesCheckInterval {
            return nil
        }
        // Den po nejnovějším uloženém kurzu. ČNB vyhlašuje všechny měny najednou, takže stačí
        // nejnovější ze všech – u zrušených měn (chorvatská kuna) poslední kurz zůstává starý.
        guard let newest = currencies.compactMap({ coverage[$0]?.last }).max(),
              let nextDay = DateOnly.calendar.date(byAdding: .day, value: 1, to: newest),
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
