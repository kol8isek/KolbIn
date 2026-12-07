import Foundation
import Observation
import Supabase

// Zdroj cen. Je schovaný za protokol, aby šel vyměnit (jiná tabulka, jiné rozhraní,
// ukázková data) bez úprav obrazovek a výpočtů.
protocol PriceProvider {
    // Denní ceny aktiv od daného dne do dneška (poslední z nich je aktuální cena).
    // Zastaralé poslední ceny nejdřív obnoví. Aktivum bez cen ve výsledku chybí.
    func recentPrices(for assetIds: [Int], since: Date) async throws -> [PricePoint]
    // Uložená historie denních cen od daného dne (pro grafy). Nic neobnovuje.
    func priceHistory(for assetIds: [Int], from: Date) async throws -> [PricePoint]
    // Uložené ceny během posledního obchodního dne (graf 1D). Nic neobnovuje.
    func intradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint]
    // Požádá o ceny během dne: aktiva se začnou průběžně ukládat a aktivum, které ještě
    // žádné nemá, dostane poslední ukončený obchodní den. Vrátí uložené ceny.
    func requestIntradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint]
}

// Ceny ze společné mezipaměti na serveru (tabulka price_history), kterou plní
// serverová funkce prices. Nejdřív se čte tabulka (jeden dotaz pro všechna aktiva);
// funkce se volá jen pro aktiva, jejichž cena chybí, je testovací, nebo ji server
// naposledy stáhl před víc než 15 minutami. Ceny během dne pro graf 1D jsou v tabulce
// price_intraday, kterou plní serverová funkce intraday.
struct SupabasePriceProvider: PriceProvider {
    // Jak dlouho je cena čerstvá (stejně jako ve funkci prices).
    static let freshMinutes: Double = 15
    // Kolik aktiv vezme funkce prices najednou (tam MAX_ASSETS).
    private let maxAssetsPerRequest = 50

    func recentPrices(for assetIds: [Int], since: Date) async throws -> [PricePoint] {
        guard !assetIds.isEmpty else { return [] }
        var rows = try await pricesFromTable(for: assetIds, from: since)
        // Poslední cena každého aktiva (řádky jsou od nejstaršího, vyhraje poslední).
        var latest: [Int: PricePoint] = [:]
        for row in rows {
            latest[row.assetId] = row
        }

        let now = Date()
        let staleIds = assetIds.filter { Self.needsUpdate(latest[$0], now: now) }
        guard !staleIds.isEmpty else { return rows }

        do {
            for start in stride(from: 0, to: staleIds.count, by: maxAssetsPerRequest) {
                let batch = Array(staleIds.dropFirst(start).prefix(maxAssetsPerRequest))
                // Ceny od funkce jsou na konci, takže v telefonu přepíšou starší cenu téhož dne.
                rows += try await pricesFromServer(for: batch)
            }
        } catch where !error.isCancellation {
            // Server ceny neobnovil (výpadek EODHD, vyčerpaný limit): zůstanou ceny
            // z tabulky, které už aplikace má. Zrušené načítání se předá dál.
        }
        return rows
    }

    func priceHistory(for assetIds: [Int], from: Date) async throws -> [PricePoint] {
        guard !assetIds.isEmpty else { return [] }
        return try await pricesFromTable(for: assetIds, from: from)
    }

    // Potřebuje cena obnovit? Ano, když chybí, je testovací, nebo ji server stáhl
    // před víc než 15 minutami.
    static func needsUpdate(_ price: PricePoint?, now: Date) -> Bool {
        guard let price else { return true }
        let freshSince = now.addingTimeInterval(-freshMinutes * 60)
        return price.source == "test" || (price.fetchedAt ?? .distantPast) < freshSince
    }

    // Ceny aktiv z tabulky od daného dne, od nejstaršího – jeden dotaz pro všechna aktiva.
    // Server vrací nejvýš 1000 řádků najednou, proto se čte po stránkách, dokud
    // nepřijde neúplná stránka (rok historie jedné akcie je asi 250 řádků).
    private func pricesFromTable(for assetIds: [Int], from: Date) async throws -> [PricePoint] {
        let pageSize = 1000
        var all: [PricePoint] = []
        while true {
            let page: [PricePoint] = try await supabase.from("price_history")
                .select("id_asset, price_date, close_price, fetched_at, source")
                .in("id_asset", values: assetIds)
                .gte("price_date", value: DateOnly.string(from: from))
                .order("price_date")
                .order("id_asset")
                .range(from: all.count, to: all.count + pageSize - 1)
                .execute()
                .value
            all += page
            if page.count < pageSize {
                return all
            }
        }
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

    // MARK: Ceny během dne (graf 1D)

    // Ceny během dne z tabulky price_intraday – jeden dotaz pro všechna aktiva, po stránkách
    // (20 aktiv × 27 cen akcie je přes 500 řádků, kryptoměna má 96 cen).
    func intradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
        guard !assetIds.isEmpty else { return [] }
        let pageSize = 1000
        var all: [IntradayPoint] = []
        while true {
            let page: [IntradayPoint] = try await supabase.from("price_intraday")
                .select("id_asset, price_time, price")
                .in("id_asset", values: assetIds)
                .order("id_asset")
                .order("price_time")
                .range(from: all.count, to: all.count + pageSize - 1)
                .execute()
                .value
            all += page
            if page.count < pageSize {
                return all
            }
        }
    }

    // Serverová funkce intraday: aktiva označí jako otevřená v grafu 1D (plánovač pak
    // jejich ceny týden ukládá), chybějící doplní a vrátí ceny. Po 50 aktivech.
    func requestIntradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
        struct Request: Encodable {
            let assetIds: [Int]
            enum CodingKeys: String, CodingKey { case assetIds = "asset_ids" }
        }
        struct Response: Decodable { let prices: [IntradayPoint] }
        var all: [IntradayPoint] = []
        for start in stride(from: 0, to: assetIds.count, by: maxAssetsPerRequest) {
            let batch = Array(assetIds.dropFirst(start).prefix(maxAssetsPerRequest))
            let response: Response = try await supabase.functions.invoke(
                "intraday", options: FunctionInvokeOptions(body: Request(assetIds: batch)))
            all += response.prices
        }
        return all
    }
}

// Tržní data pro výpočty: poslední ceny aktiv, kurzy ČNB a pro grafy na Přehledu
// i historie cen.
//
// Odkud se berou (krok 3.3):
//   1. z telefonu (MarketDataCache) – hned a bez sítě, takže se obrazovka ukáže okamžitě,
//   2. ze serveru – jen ceny, na které se telefon neptal posledních 15 minut, a kurzy,
//      které v telefonu chybí (nejvýš jednou za hodinu se zkontrolují nové),
//   3. ze serverové funkce prices – rozhoduje SupabasePriceProvider, když chybí i na serveru.
// Opakované otevření obrazovky do 15 minut tak na server nic neposílá.
//
// Historie cen (krok 4.1): s každou kontrolou cen přijdou ceny za poslední dva týdny,
// takže se historie v telefonu sama prodlužuje. Celá historie aktiva od prvního obchodu
// se stahuje jen jednou (třetí dotaz), stejně jako mezera po delší době bez otevření aplikace.
//
// Detail aktiva (krok 4.2) si stejným způsobem doplní historii za zvolené období a kurzy
// měny aktiva. Aktiva, která uživatel nedrží ani nesleduje (otevřená z hledání), se neukládají
// do telefonu, ale do druhého skladu jen v paměti, který zmizí se zavřením aplikace.
//
// Ceny během dne (graf 1D, krok 4.3) se načítají, až když uživatel přepne graf na 1D.
//
// Sledovaná aktiva (krok 5.1) má telefon stejně jako držená: ceny za poslední měsíc
// a kurzy jejich měn, pro všechna aktiva seznamu najednou (loadWatchlistPrices).
@MainActor
@Observable
final class MarketDataService {
    private(set) var prices: [Int: PricePoint] = [:]
    private(set) var converter = CurrencyConverter(rates: [])
    // Historie denních cen aktiv od nejstarší (jen když ji obrazovka chtěla – Přehled).
    private(set) var history: [Int: [PricePoint]] = [:]
    var loadError: String?

    // Aktiva ve watchlistech a aktiva s nesplněným cenovým upozorněním. Telefon drží
    // jejich data stejně jako data držených aktiv, proto je úklid v load nesmaže.
    // Nastavuje je MainTabView, jakmile se watchlisty i upozornění načtou; nil = ještě
    // se nenačetly a úklid počká, aby nesmazal sledovaná aktiva.
    var watchedAssetIds: Set<Int>?

    // Kolik načítání ze serveru právě běží. Nové může začít, než předchozí skončí,
    // proto počet – s jedním Bool by první dokončené schovalo kolečko i tomu druhému.
    private var runningLoads = 0
    var isLoading: Bool { runningLoads > 0 }

    private let priceProvider: PriceProvider
    private let cache: MarketDataCache
    // Sklad jen v paměti pro aktiva, která uživatel nedrží: telefon ukládá jen data
    // jeho aktiv, ale Detail aktiva z hledání potřebuje ceny a kurzy také.
    private let memoryCache = MarketDataCache(inMemory: true)

    // Na co se aplikace od spuštění už ptala. Aktivum bez ceny a kurzy, které server nemá
    // (obchod před rokem 2020), se v telefonu nikdy neobjeví – bez téhle paměti by se
    // na ně ptala při každém otevření obrazovky.
    private var pricesAskedAt: [Int: Date] = [:]        // aktivum → kdy naposledy
    private var ratesFetchedFrom: [String: Date] = [:]  // měna → od kterého dne se stahovala
    // Totéž pro sklad v paměti (aktiva, která uživatel nedrží, a měny, ve kterých nic nemá).
    // Musí být zvlášť: když uživatel aktivum z hledání koupí, telefon jeho cenu ještě nemá
    // a nesmí si myslet, že se na ni před chvílí ptal.
    private var memoryPricesAskedAt: [Int: Date] = [:]
    private var memoryRatesFetchedFrom: [String: Date] = [:]
    // Kdy se aplikace naposledy ptala na nové kurzy dané měny (Detail aktiva je
    // kontroluje jen pro měnu aktiva, ne pro všechny najednou).
    private var ratesAskedAt: [String: Date] = [:]
    // Kdy se aplikace naposledy ptala serveru na ceny aktiva během dne – zvlášť pro
    // telefon a pro sklad v paměti (ze stejného důvodu jako u denních cen).
    private var intradayAskedAt: [Int: Date] = [:]
    private var memoryIntradayAskedAt: [Int: Date] = [:]
    // Kdy aplikace naposledy zavolala serverovou funkci intraday pro aktivum.
    private var intradayRequestedAt: [Int: Date] = [:]

    // Jak často se kontrolují nové kurzy ČNB (vyhlašují se jednou denně).
    static let ratesCheckInterval: TimeInterval = 60 * 60
    // Jak často aplikace serverové funkci intraday připomene, že aktivum chce v grafu 1D.
    // Plánovač na serveru ukládá ceny aktiv otevřených v 1D za poslední týden, proto
    // stačí jednou denně.
    static let intradayRequestInterval: TimeInterval = 24 * 60 * 60
    // Za kolik posledních dní přicházejí ceny s každou kontrolou (přes víkendy a svátky).
    static let recentDays = 14

    // cache nil = společný sklad v telefonu (testy si předají vlastní, jen v paměti).
    init(priceProvider: PriceProvider = SupabasePriceProvider(), cache: MarketDataCache? = nil) {
        self.priceProvider = priceProvider
        self.cache = cache ?? .shared
    }

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    // prices: poslední cena každého aktiva, history: starší ceny pro grafy,
    // intraday: ceny během dne pro graf 1D.
    init(prices: [PricePoint], rates: [ExchangeRate], history: [PricePoint] = [], intraday: [IntradayPoint] = []) {
        self.priceProvider = SupabasePriceProvider()
        self.cache = MarketDataCache(inMemory: true)
        self.prices = Dictionary(uniqueKeysWithValues: prices.map { ($0.assetId, $0) })
        self.history = Dictionary(grouping: (history + prices).sorted { $0.priceDate < $1.priceDate }, by: \.assetId)
        self.converter = CurrencyConverter(rates: rates)
        // Data musí být i ve skladu: load() čte z něj a prázdný sklad by je přepsal.
        cache.savePrices(prices, checkedAt: Date())
        cache.saveHistory(history)
        cache.saveRates(rates)
        cache.ratesCheckedAt = Date()
        // Kurzy jsou čerstvé a starší nejsou – Detail aktiva v náhledu nic nestahuje.
        for currency in Set(rates.map(\.currency)) {
            ratesAskedAt[currency] = Date()
            ratesFetchedFrom[currency] = .distantPast
        }
        // Historie je „úplná“, aby se náhled nepokoušel stahovat ji ze serveru.
        let fullRange = HistoryRange(from: .distantPast, until: DateOnly.today)
        cache.saveHistoryRanges(Dictionary(uniqueKeysWithValues: prices.map { ($0.assetId, fullRange) }))
        // Ceny během dne jsou čerstvé – ani na ně se náhled serveru neptá.
        let assetIds = prices.map(\.assetId)
        cache.replaceIntradayPrices(intraday, for: assetIds)
        for assetId in assetIds {
            intradayAskedAt[assetId] = Date()
            intradayRequestedAt[assetId] = Date()
        }
    }

    // Načte ceny aktiv a kurzy měn pro všechny transakce uživatele.
    // force: obnovení stažením dolů – zeptá se serveru i na data, která telefon má čerstvá.
    // includeHistory: i historie cen pro grafy (Přehled); ostatní obrazovky ji nepotřebují.
    func load(for transactions: [Transaction], assets: [Int: Asset], force: Bool = false,
              includeHistory: Bool = false) async {
        let assetIds = Array(Set(transactions.compactMap(\.assetId))).sorted()
        // Kurzy měn transakcí a měn aktiv; koruny se nepřepočítávají a setiny měn
        // (GBX – pence) se počítají přes hlavní měnu (GBP).
        let allCurrencies = transactions.map(\.currency) + assetIds.compactMap { assets[$0]?.currency }
        var currencies = Set(allCurrencies.map(CurrencyConverter.cnbCurrency(for:)))
        currencies.remove("CZK")
        let currencyList = Array(currencies)
        guard let firstTrade = transactions.map(\.tradeDate).min() else { return }
        let ratesFrom = Self.firstNeededRateDate(firstTrade: firstTrade)
        // Od kdy potřebuje graf historii cen kterého aktiva (prázdné = historii nenačítat).
        let historyNeeded = includeHistory ? Self.historyStartDates(for: transactions) : [:]

        // 1. Telefon: ukázat hned, co je uložené. Ceny aktiv, která uživatel už nemá ani
        //    nesleduje, pryč – ale až když je známo, co sleduje (watchlisty jsou načtené).
        if let watchedAssetIds {
            cache.deletePrices(exceptFor: Set(assetIds).union(watchedAssetIds))
        }
        showCached(assetIds: assetIds, currencies: currencyList, ratesFrom: ratesFrom)
        if includeHistory {
            showHistory(historyNeeded)
        }

        // 2. Co chybí nebo je staré, se doptá serveru.
        let now = Date()
        let today = DateOnly.today
        let recentFrom = DateOnly.calendar.date(byAdding: .day, value: -Self.recentDays, to: today) ?? today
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
        let needsPricesOrRates = !staleIds.isEmpty || ratesFetchFrom != nil
        guard needsPricesOrRates || includeHistory else { return }

        runningLoads += 1
        defer { runningLoads -= 1 }
        do {
            if needsPricesOrRates {
                async let loadedPrices = fetchRecentPrices(staleIds, since: recentFrom)
                async let loadedRates = Self.exchangeRates(for: currencyList, from: ratesFetchFrom)
                let newPrices = try await loadedPrices
                let newRates = try await loadedRates
                cache.savePrices(newPrices, checkedAt: now)
                // Ceny za poslední dva týdny navazují na historii v telefonu – ta je teď
                // úplná až do dneška (pokud mezera nebyla delší než dva týdny).
                extendHistoryRanges(for: staleIds, recentFrom: recentFrom, today: today, in: cache)
                for id in staleIds {
                    pricesAskedAt[id] = now
                }
                if let ratesFetchFrom {
                    cache.saveRates(newRates)
                    cache.ratesCheckedAt = now
                    for currency in currencies {
                        ratesFetchedFrom[currency] = min(ratesFetchedFrom[currency] ?? ratesFetchFrom, ratesFetchFrom)
                        ratesAskedAt[currency] = now
                    }
                }
                showCached(assetIds: assetIds, currencies: currencyList, ratesFrom: ratesFrom)
            }
            // Historie až po cenách: u nového aktiva ji funkce prices teprve uloží na server.
            if includeHistory {
                try await fetchMissingHistory(historyNeeded, recentFrom: recentFrom, today: today, in: cache)
                showHistory(historyNeeded)
            }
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

    // Historie cen z telefonu do paměti, každé aktivum od nejstarší ceny.
    private func showHistory(_ neededFrom: [Int: Date]) {
        guard let from = neededFrom.values.min() else {
            history = [:]
            return
        }
        history = cache.history(for: Array(neededFrom.keys), from: from)
    }

    private func fetchRecentPrices(_ assetIds: [Int], since: Date) async throws -> [PricePoint] {
        guard !assetIds.isEmpty else { return [] }
        return try await priceProvider.recentPrices(for: assetIds, since: since)
    }

    // MARK: - Historie cen pro grafy

    // Stáhne historii, která ve skladu chybí – jedním dotazem pro všechna taková aktiva.
    // store: telefon (aktiva uživatele), nebo sklad v paměti (ostatní aktiva).
    private func fetchMissingHistory(_ neededFrom: [Int: Date], recentFrom: Date, today: Date,
                                     in store: MarketDataCache) async throws {
        // Jen aktiva, která už mají cenu. Bez ceny nemá historii ani server (stáhne ji
        // funkce prices s první cenou) a zkusí se to znovu při příští kontrole.
        let priced = Set(store.latestPrices(for: Array(neededFrom.keys)).keys)
        let needed = neededFrom.filter { priced.contains($0.key) }
        let ranges = store.historyRanges(for: Array(needed.keys))
        let starts = Self.historyFetchStarts(neededFrom: needed, ranges: ranges, recentFrom: recentFrom)
        guard let from = starts.values.min() else { return }

        let rows = try await priceProvider.priceHistory(for: Array(starts.keys).sorted(), from: from)
        store.saveHistory(rows)
        // Historie těch aktiv je teď ve skladu od prvního potřebného dne až do dneška.
        var updated: [Int: HistoryRange] = [:]
        for (assetId, start) in starts {
            updated[assetId] = HistoryRange(from: min(ranges[assetId]?.from ?? start, start), until: today)
        }
        store.saveHistoryRanges(updated)
    }

    // Po kontrole cen: aktiva, jejichž historie končí nejvýš dva týdny zpátky, ji mají
    // díky cenám za poslední dva týdny úplnou až do dneška.
    private func extendHistoryRanges(for assetIds: [Int], recentFrom: Date, today: Date,
                                     in store: MarketDataCache) {
        var extended: [Int: HistoryRange] = [:]
        for (assetId, range) in store.historyRanges(for: assetIds) where range.until >= recentFrom {
            extended[assetId] = HistoryRange(from: range.from, until: today)
        }
        store.saveHistoryRanges(extended)
    }

    // MARK: - Detail aktiva

    // Ceny a kurzy pro Detail aktiva, jak je má telefon (nebo paměť) – hned a bez sítě,
    // aby se obrazovka ukázala okamžitě. from: začátek období grafu.
    func cachedAssetPrices(for asset: Asset, from: Date, isTracked: Bool) -> AssetPrices {
        let store = isTracked ? cache : memoryCache
        let latest = store.latestPrices(for: [asset.id])[asset.id]?.price
        let history = store.history(for: [asset.id], from: from)[asset.id] ?? []
        let currency = CurrencyConverter.cnbCurrency(for: asset.currency)
        guard currency != "CZK" else {
            return AssetPrices(latest: latest, history: history)
        }
        // Kurzy od začátku období, a kdyby poslední cena byla starší, tak i od ní.
        let ratesFrom = Self.firstNeededRateDate(firstTrade: min(from, latest?.priceDate ?? from))
        let rates = ratesStore(for: currency, isTracked: isTracked).rates(for: [currency], from: ratesFrom)
        return AssetPrices(latest: latest, history: history, converter: CurrencyConverter(rates: rates))
    }

    // Doplní ze serveru, co pro Detail aktiva chybí, a vrátí ceny a kurzy.
    //   1. poslední cenu – stejně jako load nejvýš jednou za 15 minut; aktivum, které
    //      nikdo nedrží, stáhne serverová funkce prices i s historií (počítá se do limitu),
    //   2. historii od začátku období, když ve skladu chybí (jen jednou),
    //   3. kurzy měny aktiva za stejné období (graf je v korunách), nové nejvýš jednou za hodinu.
    // isTracked: uživatel aktivum drží nebo sleduje → data se ukládají do telefonu,
    // jinak jen do paměti.
    // force: obnovení stažením dolů – zeptá se na cenu, i když je čerstvá.
    func loadAssetPrices(for asset: Asset, from: Date, isTracked: Bool, force: Bool = false) async throws -> AssetPrices {
        let store = isTracked ? cache : memoryCache
        let id = asset.id
        let now = Date()
        let today = DateOnly.today
        let recentFrom = DateOnly.calendar.date(byAdding: .day, value: -Self.recentDays, to: today) ?? today

        // 1. Poslední cena (a ceny za poslední dva týdny).
        let askedAt = isTracked ? pricesAskedAt[id] : memoryPricesAskedAt[id]
        let lastAsked = [store.latestPrices(for: [id])[id]?.checkedAt, askedAt].compactMap { $0 }.max()
        if force || Self.needsPriceCheck(checkedAt: lastAsked, now: now) {
            let recent = try await priceProvider.recentPrices(for: [id], since: recentFrom)
            store.savePrices(recent, checkedAt: now)
            extendHistoryRanges(for: [id], recentFrom: recentFrom, today: today, in: store)
            if isTracked {
                pricesAskedAt[id] = now
            } else {
                memoryPricesAskedAt[id] = now
            }
        }

        // 2. Historie od začátku období.
        try await fetchMissingHistory([id: from], recentFrom: recentFrom, today: today, in: store)

        // 3. Kurzy měny aktiva (koruny se nepřepočítávají).
        let currency = CurrencyConverter.cnbCurrency(for: asset.currency)
        if currency != "CZK" {
            let inPhone = isInPhone(currency, isTracked: isTracked)
            let ratesStore = inPhone ? cache : memoryCache
            let latestDate = store.latestPrices(for: [id])[id]?.price.priceDate
            var coverage: [String: (first: Date, last: Date)] = [:]
            coverage[currency] = ratesStore.rateCoverage(for: currency)
            let start = Self.ratesFetchStart(currencies: [currency], firstTrade: min(from, latestDate ?? from),
                                             coverage: coverage,
                                             fetchedFrom: inPhone ? ratesFetchedFrom : memoryRatesFetchedFrom,
                                             checkedAt: ratesAskedAt[currency], now: now)
            if let start {
                ratesStore.saveRates(try await Self.exchangeRates(for: [currency], from: start))
                ratesAskedAt[currency] = now
                if inPhone {
                    ratesFetchedFrom[currency] = min(ratesFetchedFrom[currency] ?? start, start)
                } else {
                    memoryRatesFetchedFrom[currency] = min(memoryRatesFetchedFrom[currency] ?? start, start)
                }
            }
        }
        return cachedAssetPrices(for: asset, from: from, isTracked: isTracked)
    }

    // Ukládají se kurzy měny do telefonu? Ano, když uživatel aktivum drží nebo sleduje,
    // nebo když telefon kurzy té měny už má (uživatel v ní obchoduje). Jinak jen do paměti.
    private func isInPhone(_ currency: String, isTracked: Bool) -> Bool {
        isTracked || cache.rateCoverage(for: currency) != nil
    }

    private func ratesStore(for currency: String, isTracked: Bool) -> MarketDataCache {
        isInPhone(currency, isTracked: isTracked) ? cache : memoryCache
    }

    // MARK: - Ceny během dne (graf 1D)

    // Ceny během posledního obchodního dne, jak je má telefon (nebo paměť) – hned a bez sítě.
    // isTracked: aktiva, která uživatel drží nebo sleduje (telefon), jinak aktivum otevřené
    // z hledání (paměť).
    func cachedIntraday(for assetIds: [Int], isTracked: Bool) -> [Int: [IntradayPoint]] {
        (isTracked ? cache : memoryCache).intradayPrices(for: assetIds)
    }

    // Doplní ze serveru ceny během dne (graf 1D) a vrátí je, u každého aktiva od nejstarší.
    //   1. tabulku price_intraday přečte nejvýš jednou za 15 minut (jeden dotaz pro všechna
    //      aktiva) – plánovač na serveru ji obnovuje každých 15 minut,
    //   2. serverovou funkci intraday zavolá jen pro aktiva, která na serveru ceny ještě
    //      nemají, a jednou denně pro ostatní, aby je plánovač ukládal i další týden.
    // force: obnovení stažením dolů – zeptá se serveru, i když se ptal před chvílí.
    func loadIntraday(for assetIds: [Int], isTracked: Bool, force: Bool = false) async throws -> [Int: [IntradayPoint]] {
        let store = isTracked ? cache : memoryCache
        let now = Date()
        let askedAt = isTracked ? intradayAskedAt : memoryIntradayAskedAt
        let staleIds = force ? assetIds : assetIds.filter { Self.needsPriceCheck(checkedAt: askedAt[$0], now: now) }
        guard !staleIds.isEmpty else {
            return store.intradayPrices(for: assetIds)
        }

        // 1. Tabulka na serveru.
        var points = try await priceProvider.intradayPrices(for: staleIds)

        // 2. Serverová funkce pro aktiva bez cen a pro ta, o která se dnes ještě nežádalo.
        let withPrices = Set(points.map(\.assetId))
        let requestIds = staleIds.filter { id in
            guard withPrices.contains(id), let requestedAt = intradayRequestedAt[id] else { return true }
            return now.timeIntervalSince(requestedAt) >= Self.intradayRequestInterval
        }
        if !requestIds.isEmpty {
            let requested = try await priceProvider.requestIntradayPrices(for: requestIds)
            // Ceny od funkce jsou novější než ceny z tabulky (mohla doplnit chybějící den).
            points = points.filter { !requestIds.contains($0.assetId) } + requested
            for id in requestIds {
                intradayRequestedAt[id] = now
            }
        }

        store.replaceIntradayPrices(points, for: staleIds)
        for id in staleIds {
            if isTracked {
                intradayAskedAt[id] = now
            } else {
                memoryIntradayAskedAt[id] = now
            }
        }
        return store.intradayPrices(for: assetIds)
    }

    // MARK: - Sledovaná aktiva (krok 5.1)

    // Od kdy jsou potřeba ceny sledovaných aktiv: malý graf v řádku ukazuje poslední měsíc.
    static func watchlistStart(today: Date) -> Date {
        DateOnly.calendar.date(byAdding: .month, value: -1, to: today) ?? today
    }

    // Ceny a kurzy sledovaných aktiv, jak je má telefon – hned a bez sítě.
    func cachedWatchlistPrices(for assets: [Asset]) -> WatchlistPrices {
        let ids = assets.map(\.id)
        let latest = cache.latestPrices(for: ids).mapValues(\.price)
        let history = cache.history(for: ids, from: Self.watchlistStart(today: DateOnly.today))
        // Cena v Kč se počítá kurzem ze dne poslední ceny, proto kurzy od té nejstarší.
        let oldestLatest = latest.values.map(\.priceDate).min() ?? DateOnly.today
        let rates = cache.rates(for: Self.foreignCurrencies(of: assets),
                                from: Self.firstNeededRateDate(firstTrade: oldestLatest))
        return WatchlistPrices(latest: latest, history: history, converter: CurrencyConverter(rates: rates))
    }

    // Doplní ze serveru ceny a kurzy sledovaných aktiv a vrátí je. Pro všechna aktiva
    // seznamu najednou, ne po jednom:
    //   1. poslední ceny (s cenami za poslední dva týdny) jedním dotazem, jen u aktiv,
    //      na která se telefon neptal posledních 15 minut – stejně jako load,
    //   2. historii za poslední měsíc pro malý graf, jen když v telefonu chybí (jednou),
    //   3. kurzy jejich měn: chybějící hned, nové nejvýš jednou za hodinu.
    // Data se ukládají do telefonu – sledovaná aktiva má telefon stejně jako držená.
    // force: obnovení stažením dolů – zeptá se na ceny a kurzy, i když jsou čerstvé.
    func loadWatchlistPrices(for assets: [Asset], force: Bool = false) async throws -> WatchlistPrices {
        let ids = assets.map(\.id)
        guard !ids.isEmpty else { return WatchlistPrices() }
        let now = Date()
        let today = DateOnly.today
        let recentFrom = DateOnly.calendar.date(byAdding: .day, value: -Self.recentDays, to: today) ?? today

        // 1. Poslední ceny.
        let cachedPrices = cache.latestPrices(for: ids)
        let staleIds = force ? ids : ids.filter { id in
            // Kdy se aplikace ptala naposledy, i když server cenu neměl.
            let lastAsked = [cachedPrices[id]?.checkedAt, pricesAskedAt[id]].compactMap { $0 }.max()
            return Self.needsPriceCheck(checkedAt: lastAsked, now: now)
        }
        if !staleIds.isEmpty {
            let recent = try await priceProvider.recentPrices(for: staleIds, since: recentFrom)
            cache.savePrices(recent, checkedAt: now)
            extendHistoryRanges(for: staleIds, recentFrom: recentFrom, today: today, in: cache)
            for id in staleIds {
                pricesAskedAt[id] = now
            }
        }

        // 2. Historie za poslední měsíc (jedním dotazem pro všechna aktiva, kterým chybí).
        let start = Self.watchlistStart(today: today)
        try await fetchMissingHistory(Dictionary(uniqueKeysWithValues: ids.map { ($0, start) }),
                                      recentFrom: recentFrom, today: today, in: cache)

        // 3. Kurzy měn sledovaných aktiv, od nejstarší poslední ceny.
        let currencies = Self.foreignCurrencies(of: assets)
        if !currencies.isEmpty {
            let oldestLatest = cache.latestPrices(for: ids).values.map(\.price.priceDate).min() ?? today
            var coverage: [String: (first: Date, last: Date)] = [:]
            for currency in currencies {
                coverage[currency] = cache.rateCoverage(for: currency)
            }
            // Na nové kurzy se aplikace ptá nejvýš jednou za hodinu. Měna, na kterou se
            // od spuštění ještě neptala (nil), se zkontroluje hned.
            let askedTimes = currencies.map { ratesAskedAt[$0] }
            let checkedAt = force || askedTimes.contains(nil) ? nil : askedTimes.compactMap { $0 }.min()
            let ratesStart = Self.ratesFetchStart(currencies: Set(currencies), firstTrade: oldestLatest,
                                                  coverage: coverage,
                                                  fetchedFrom: force ? [:] : ratesFetchedFrom,
                                                  checkedAt: checkedAt, now: now)
            if let ratesStart {
                cache.saveRates(try await Self.exchangeRates(for: currencies, from: ratesStart))
                for currency in currencies {
                    ratesAskedAt[currency] = now
                    ratesFetchedFrom[currency] = min(ratesFetchedFrom[currency] ?? ratesStart, ratesStart)
                }
            }
        }
        return cachedWatchlistPrices(for: assets)
    }

    // Měny aktiv, které se přepočítávají na koruny, seřazené. Setiny měny (GBX – pence)
    // se počítají přes hlavní měnu (GBP).
    private static func foreignCurrencies(of assets: [Asset]) -> [String] {
        var currencies = Set(assets.map { CurrencyConverter.cnbCurrency(for: $0.currency) })
        currencies.remove("CZK")
        return currencies.sorted()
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

    // Od kdy potřebuje graf historii cen každého aktiva: týden před jeho prvním obchodem,
    // aby i den nákupu (třeba o víkendu) měl předchozí cenu.
    static func historyStartDates(for transactions: [Transaction]) -> [Int: Date] {
        var firstTrades: [Int: Date] = [:]
        for transaction in transactions {
            guard let assetId = transaction.assetId else { continue }
            firstTrades[assetId] = min(firstTrades[assetId] ?? transaction.tradeDate, transaction.tradeDate)
        }
        return firstTrades.mapValues { DateOnly.calendar.date(byAdding: .day, value: -7, to: $0) ?? $0 }
    }

    // Od kdy stáhnout historii cen kterého aktiva (prázdný slovník = nic nestahovat).
    //   - historie v telefonu chybí, nebo začíná později, než je potřeba → od potřebného dne,
    //   - historie končí dřív než ceny za poslední dva týdny (aplikace byla dlouho
    //     zavřená) → mezeru od posledního doplněného dne.
    static func historyFetchStarts(neededFrom: [Int: Date], ranges: [Int: HistoryRange],
                                   recentFrom: Date) -> [Int: Date] {
        var starts: [Int: Date] = [:]
        for (assetId, needed) in neededFrom {
            if let range = ranges[assetId], range.from <= needed {
                if range.until < recentFrom {
                    starts[assetId] = range.until
                }
            } else {
                starts[assetId] = needed
            }
        }
        return starts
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

// Ceny a kurzy pro Detail aktiva.
struct AssetPrices {
    var latest: PricePoint?           // poslední známá cena (v měně aktiva), nil = server ji nemá
    var history: [PricePoint] = []    // denní ceny od začátku období grafu, od nejstarší
    var converter = CurrencyConverter(rates: [])   // kurzy měny aktiva za stejné období
}

// Ceny a kurzy pro seznam sledovaných aktiv (podle id aktiva).
struct WatchlistPrices {
    var latest: [Int: PricePoint] = [:]       // poslední známá cena každého aktiva (v jeho měně)
    var history: [Int: [PricePoint]] = [:]    // denní ceny za poslední měsíc, od nejstarší
    var converter = CurrencyConverter(rates: [])   // kurzy měn aktiv ke dnům posledních cen
}
