import XCTest
@testable import Kolbin

// Testy kopie tržních dat v telefonu (SwiftData, jen v paměti) a rozhodování,
// kdy se ptát serveru.
@MainActor
final class MarketDataCacheTests: XCTestCase {

    // MARK: - Sklad v telefonu

    // Cena uložená jako text se po načtení nezkreslí (0,1 i dlouhá desetinná čísla).
    func testPriceIsStoredExactly() {
        let cache = MarketDataCache(inMemory: true)
        let price = PricePoint(assetId: 1, priceDate: day("2026-11-30"),
                               closePrice: Decimal(string: "60883.5703125") ?? 0)
        cache.savePrices([price, PricePoint(assetId: 2, priceDate: day("2026-11-30"), closePrice: Decimal(string: "0.1") ?? 0)],
                         checkedAt: Date())

        let latest = cache.latestPrices(for: [1, 2])
        XCTAssertEqual(latest[1]?.price.closePrice, Decimal(string: "60883.5703125"))
        XCTAssertEqual(latest[2]?.price.closePrice, Decimal(string: "0.1"))
    }

    // Vrací se nejnovější cena; cena ve stejném dni se přepíše, ne zdvojí.
    func testLatestPriceAndSameDayOverwrite() {
        let cache = MarketDataCache(inMemory: true)
        cache.savePrices([PricePoint(assetId: 1, priceDate: day("2026-11-27"), closePrice: 100)], checkedAt: Date())
        cache.savePrices([PricePoint(assetId: 1, priceDate: day("2026-11-30"), closePrice: 110)], checkedAt: Date())
        cache.savePrices([PricePoint(assetId: 1, priceDate: day("2026-11-30"), closePrice: 112)], checkedAt: Date())

        XCTAssertEqual(cache.latestPrices(for: [1])[1]?.price.closePrice, 112)
    }

    // Telefon drží jen ceny aktiv, která uživatel má.
    func testPricesOfOtherAssetsAreDeleted() {
        let cache = MarketDataCache(inMemory: true)
        cache.savePrices([PricePoint(assetId: 1, priceDate: day("2026-11-30"), closePrice: 1),
                          PricePoint(assetId: 2, priceDate: day("2026-11-30"), closePrice: 2)], checkedAt: Date())
        cache.deletePrices(exceptFor: [1])

        XCTAssertEqual(Set(cache.latestPrices(for: [1, 2]).keys), [1])
    }

    // Kurzy se ukládají jen jednou a pamatuje se, od kdy do kdy je telefon má.
    func testRatesAreSavedOnceWithCoverage() {
        let cache = MarketDataCache(inMemory: true)
        let rates = [rate("USD", "2026-11-27", "22.5"), rate("USD", "2026-11-30", "22.404")]
        cache.saveRates(rates)
        cache.saveRates(rates)

        XCTAssertEqual(cache.rates(for: ["USD"], from: day("2026-11-01")).count, 2)
        XCTAssertEqual(cache.rates(for: ["USD"], from: day("2026-11-30")).first?.rate, Decimal(string: "22.404"))
        XCTAssertEqual(cache.rateCoverage(for: "USD")?.first, day("2026-11-27"))
        XCTAssertEqual(cache.rateCoverage(for: "USD")?.last, day("2026-11-30"))
        XCTAssertNil(cache.rateCoverage(for: "EUR"))
    }

    // Po odhlášení v telefonu nic nezůstane.
    func testDeleteAllRemovesEverything() {
        let cache = MarketDataCache(inMemory: true)
        cache.savePrices([PricePoint(assetId: 1, priceDate: day("2026-11-30"), closePrice: 1)], checkedAt: Date())
        cache.saveRates([rate("USD", "2026-11-30", "22")])
        cache.ratesCheckedAt = Date()
        cache.deleteAll()

        XCTAssertTrue(cache.latestPrices(for: [1]).isEmpty)
        XCTAssertNil(cache.rateCoverage(for: "USD"))
        XCTAssertNil(cache.ratesCheckedAt)
    }

    // MARK: - Kdy se ptát serveru

    func testPriceCheckAfterFifteenMinutes() {
        let now = Date()
        XCTAssertTrue(MarketDataService.needsPriceCheck(checkedAt: nil, now: now))
        XCTAssertFalse(MarketDataService.needsPriceCheck(checkedAt: now.addingTimeInterval(-5 * 60), now: now))
        XCTAssertTrue(MarketDataService.needsPriceCheck(checkedAt: now.addingTimeInterval(-16 * 60), now: now))
    }

    // Chybí měna nebo kurz z doby prvního obchodu → stáhnout všechno od 10 dní před ním.
    func testMissingRatesAreFetchedFromStart() {
        let firstTrade = day("2026-10-21")
        let expectedStart = MarketDataService.firstNeededRateDate(firstTrade: firstTrade)

        XCTAssertEqual(MarketDataService.ratesFetchStart(currencies: ["USD"], firstTrade: firstTrade,
                                                         coverage: [:], checkedAt: nil, now: Date()),
                       expectedStart)
        // Telefon má kurzy až od listopadu, obchod je z října.
        let lateCoverage = ["USD": (first: day("2026-11-02"), last: day("2026-11-30"))]
        XCTAssertEqual(MarketDataService.ratesFetchStart(currencies: ["USD"], firstTrade: firstTrade,
                                                         coverage: lateCoverage, checkedAt: Date(), now: Date()),
                       expectedStart)
    }

    // Kurzy kompletní: do hodiny od poslední kontroly nic, potom jen dny po posledním kurzu.
    func testCompleteRatesAreCheckedHourly() {
        let firstTrade = day("2026-10-21")
        let coverage = ["USD": (first: day("2026-10-09"), last: day("2026-11-27"))]
        let now = Date()

        XCTAssertNil(MarketDataService.ratesFetchStart(currencies: ["USD"], firstTrade: firstTrade, coverage: coverage,
                                                       checkedAt: now.addingTimeInterval(-10 * 60), now: now))
        XCTAssertEqual(MarketDataService.ratesFetchStart(currencies: ["USD"], firstTrade: firstTrade, coverage: coverage,
                                                         checkedAt: now.addingTimeInterval(-2 * 60 * 60), now: now),
                       day("2026-11-28"))
    }

    // Server kurzy z doby prvního obchodu vůbec nemá (obchod před rokem 2020): celé se
    // stahují jen jednou, potom už jen nové dny.
    func testRatesMissingOnServerAreFetchedOnlyOnce() {
        let firstTrade = day("2019-05-06")
        let start = MarketDataService.firstNeededRateDate(firstTrade: firstTrade)
        let coverage = ["USD": (first: day("2020-01-02"), last: day("2026-11-27"))]
        let now = Date()

        XCTAssertEqual(MarketDataService.ratesFetchStart(currencies: ["USD"], firstTrade: firstTrade,
                                                         coverage: coverage, checkedAt: now, now: now), start)
        XCTAssertNil(MarketDataService.ratesFetchStart(currencies: ["USD"], firstTrade: firstTrade,
                                                       coverage: coverage, fetchedFrom: ["USD": start],
                                                       checkedAt: now, now: now))
        XCTAssertEqual(MarketDataService.ratesFetchStart(currencies: ["USD"], firstTrade: firstTrade,
                                                         coverage: coverage, fetchedFrom: ["USD": start],
                                                         checkedAt: now.addingTimeInterval(-2 * 60 * 60), now: now),
                       day("2026-11-28"))
    }

    // Zrušená měna (chorvatská kuna do konce roku 2022) nesmí nové dny stahovat od roku 2023.
    func testDiscontinuedCurrencyDoesNotSlowDownUpdates() {
        let coverage = ["USD": (first: day("2022-01-03"), last: day("2026-11-27")),
                        "HRK": (first: day("2022-01-03"), last: day("2022-12-30"))]
        XCTAssertEqual(MarketDataService.ratesFetchStart(currencies: ["USD", "HRK"], firstTrade: day("2022-01-10"),
                                                         coverage: coverage, checkedAt: nil, now: Date()),
                       day("2026-11-28"))
    }

    // Na aktivum, které cenu nemá ani na serveru, se aplikace neptá při každém otevření.
    // Obnovení stažením dolů (force) se zeptá vždy.
    func testAssetWithoutPriceIsNotAskedAgain() async {
        let provider = EmptyPriceProvider()
        let service = MarketDataService(priceProvider: provider, cache: MarketDataCache(inMemory: true))
        // Nákup v korunách, aby nebyly potřeba kurzy ze serveru.
        let buy = Transaction(id: 1, portfolioId: 1, assetId: 8, type: .buy, quantity: 1, pricePerUnit: 100,
                              fee: 0, currency: "CZK", tradeDate: day("2026-11-27"), externalId: nil,
                              source: .manual, importedAt: nil, note: nil, createdAt: Date())

        await service.load(for: [buy], assets: [:])
        await service.load(for: [buy], assets: [:])
        XCTAssertEqual(provider.callCount, 1)

        await service.load(for: [buy], assets: [:], force: true)
        XCTAssertEqual(provider.callCount, 2)
        XCTAssertFalse(service.isLoading)
    }

    // Ukázková data (náhledy) zůstanou i po načtení, které čte ze skladu, a na server se nejde.
    func testSampleDataSurviveLoad() async {
        let service = MarketDataService(prices: SampleData.prices, rates: SampleData.rates)
        let assets = Dictionary(uniqueKeysWithValues: SampleData.assets.map { ($0.id, $0) })
        await service.load(for: SampleData.transactions, assets: assets)

        XCTAssertEqual(service.prices.count, SampleData.prices.count)
        XCTAssertNotNil(service.converter.czk(1, currency: "USD", on: day("2026-10-21")))
        XCTAssertNil(service.loadError)
    }

    // MARK: - Historie cen pro grafy

    // Historie se čte od nejstarší ceny a její uložení nezmění, kdy se telefon naposledy
    // ptal na poslední cenu (jinak by se kontrola cen zbytečně odkládala nebo opakovala).
    func testHistoryIsStoredWithoutChangingPriceCheck() {
        let cache = MarketDataCache(inMemory: true)
        let checkedAt = Date(timeIntervalSince1970: 1_000)
        cache.savePrices([PricePoint(assetId: 1, priceDate: day("2026-11-30"), closePrice: 110)], checkedAt: checkedAt)
        cache.saveHistory([PricePoint(assetId: 1, priceDate: day("2026-11-27"), closePrice: 100),
                           PricePoint(assetId: 1, priceDate: day("2026-11-30"), closePrice: 111),
                           PricePoint(assetId: 2, priceDate: day("2026-11-27"), closePrice: 5)])

        let history = cache.history(for: [1], from: day("2026-11-01"))
        XCTAssertEqual(history[1]?.map(\.closePrice), [100, 111])
        XCTAssertNil(history[2])
        XCTAssertEqual(cache.latestPrices(for: [1])[1]?.checkedAt, checkedAt)
    }

    // Kdy se historie stahuje: nové aktivum, starší obchod, nebo mezera po dlouhé době.
    func testHistoryFetchStarts() {
        let recentFrom = day("2026-11-21")
        let needed = [1: day("2026-01-03"), 2: day("2025-06-01"), 3: day("2026-03-01"), 4: day("2026-02-01")]
        let ranges = [
            2: HistoryRange(from: day("2026-01-01"), until: day("2026-12-05")),  // nový starší obchod
            3: HistoryRange(from: day("2026-03-01"), until: day("2026-12-05")),  // úplná
            4: HistoryRange(from: day("2026-02-01"), until: day("2026-10-15")),  // mezera
        ]
        let starts = MarketDataService.historyFetchStarts(neededFrom: needed, ranges: ranges, recentFrom: recentFrom)
        XCTAssertEqual(starts, [1: day("2026-01-03"), 2: day("2025-06-01"), 4: day("2026-10-15")])
    }

    // Celá historie aktiva se stáhne jen jednou. Další načtení i obnovení stažením dolů
    // ji jen prodlouží cenami za poslední dva týdny, které chodí s kontrolou cen.
    func testHistoryIsDownloadedOnlyOnce() async {
        let today = DateOnly.today
        let rows = (0...60).map { daysAgo in
            PricePoint(assetId: 8, priceDate: DateOnly.calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today,
                       closePrice: Decimal(100 + daysAgo))
        }
        let provider = HistoryPriceProvider(rows: rows)
        let service = MarketDataService(priceProvider: provider, cache: MarketDataCache(inMemory: true))
        let buyDate = DateOnly.calendar.date(byAdding: .day, value: -40, to: today) ?? today
        let buy = Transaction(id: 1, portfolioId: 1, assetId: 8, type: .buy, quantity: 1, pricePerUnit: 100,
                              fee: 0, currency: "CZK", tradeDate: buyDate, externalId: nil,
                              source: .manual, importedAt: nil, note: nil, createdAt: Date())

        await service.load(for: [buy], assets: [:], includeHistory: true)
        await service.load(for: [buy], assets: [:], includeHistory: true)
        await service.load(for: [buy], assets: [:], force: true, includeHistory: true)

        XCTAssertEqual(provider.recentCallCount, 2)
        // Historie od týdne před nákupem, stažená jednou.
        XCTAssertEqual(provider.historyStarts, [DateOnly.calendar.date(byAdding: .day, value: -47, to: today) ?? today])
        XCTAssertEqual(service.history[8]?.count, 48)
        XCTAssertEqual(service.history[8]?.last?.priceDate, today)
        XCTAssertNil(service.loadError)
    }

    // Detail aktiva: aktivum, které uživatel nedrží, se do telefonu neukládá – jen do paměti,
    // kde zůstane, dokud aplikace běží (podruhé se nic nestahuje). Když ho uživatel drží,
    // uloží se do telefonu.
    func testUnheldAssetIsKeptOnlyInMemory() async throws {
        let today = DateOnly.today
        let rows = (0...60).map { daysAgo in
            PricePoint(assetId: 9, priceDate: DateOnly.calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today,
                       closePrice: Decimal(100 + daysAgo))
        }
        let provider = HistoryPriceProvider(rows: rows)
        let phone = MarketDataCache(inMemory: true)
        let service = MarketDataService(priceProvider: provider, cache: phone)
        let asset = Asset(id: 9, isin: "CZ0005112300", symbol: "CEZ", name: "ČEZ", assetType: .stock,
                          currency: "CZK", exchange: "PR", figi: nil, createdAt: Date())
        let monthAgo = DateOnly.calendar.date(byAdding: .day, value: -30, to: today) ?? today

        let first = try await service.loadAssetPrices(for: asset, from: monthAgo, isTracked: false)
        let second = try await service.loadAssetPrices(for: asset, from: monthAgo, isTracked: false)

        XCTAssertEqual(first.latest?.priceDate, today)
        XCTAssertEqual(first.history.count, 31)
        XCTAssertEqual(second.history.count, 31)
        XCTAssertEqual(provider.recentCallCount, 1)
        XCTAssertEqual(provider.historyStarts, [monthAgo])
        XCTAssertTrue(phone.latestPrices(for: [9]).isEmpty)

        // Uživatel aktivum koupil: data se stáhnou do telefonu.
        _ = try await service.loadAssetPrices(for: asset, from: monthAgo, isTracked: true)
        XCTAssertEqual(phone.latestPrices(for: [9])[9]?.price.priceDate, today)
        XCTAssertEqual(phone.history(for: [9], from: monthAgo)[9]?.count, 31)
    }

    // MARK: - Sledovaná aktiva

    // Ceny všech sledovaných aktiv přijdou najednou: jeden dotaz na poslední ceny a jeden
    // na historii za měsíc. Do 15 minut se znovu nic nestahuje a data jsou v telefonu.
    func testWatchlistPricesAreLoadedTogetherAndOnce() async throws {
        let today = DateOnly.today
        let rows = [9, 11].flatMap { assetId in
            (0...60).map { daysAgo in
                PricePoint(assetId: assetId,
                           priceDate: DateOnly.calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today,
                           closePrice: Decimal(100 + daysAgo))
            }
        }
        let provider = HistoryPriceProvider(rows: rows)
        let phone = MarketDataCache(inMemory: true)
        let service = MarketDataService(priceProvider: provider, cache: phone)
        // Aktiva v korunách, aby nebyly potřeba kurzy ze serveru.
        let assets = [9, 11].map { id in
            Asset(id: id, isin: nil, symbol: "A\(id)", name: "Aktivum \(id)", assetType: .stock, currency: "CZK",
                  exchange: "PR", figi: nil, createdAt: Date())
        }
        let monthStart = MarketDataService.watchlistStart(today: today)

        let first = try await service.loadWatchlistPrices(for: assets)
        let second = try await service.loadWatchlistPrices(for: assets)

        XCTAssertEqual(provider.recentCallCount, 1)
        XCTAssertEqual(provider.historyStarts, [monthStart])
        XCTAssertEqual(first.latest[9]?.priceDate, today)
        XCTAssertEqual(first.latest[11]?.priceDate, today)
        XCTAssertEqual(second.history[11]?.count, rows.filter { $0.assetId == 11 && $0.priceDate >= monthStart }.count)
        XCTAssertEqual(phone.latestPrices(for: [9, 11]).count, 2)
    }

    // Úklid cen v telefonu nesmaže sledovaná aktiva. Dokud se seznamy nenačetly (nil),
    // nemaže nic, aby omylem nesmazal aktiva, která uživatel sleduje.
    func testCleanupKeepsWatchedAssets() async {
        let phone = MarketDataCache(inMemory: true)
        let service = MarketDataService(priceProvider: EmptyPriceProvider(), cache: phone)
        phone.savePrices([1, 5, 6].map { PricePoint(assetId: $0, priceDate: day("2026-12-04"), closePrice: 100) },
                         checkedAt: Date())
        // Uživatel drží aktivum 1 (nákup v korunách, aby nebyly potřeba kurzy).
        let buy = Transaction(id: 1, portfolioId: 1, assetId: 1, type: .buy, quantity: 1, pricePerUnit: 100,
                              fee: 0, currency: "CZK", tradeDate: day("2026-11-27"), externalId: nil,
                              source: .manual, importedAt: nil, note: nil, createdAt: Date())

        await service.load(for: [buy], assets: [:])
        XCTAssertEqual(Set(phone.latestPrices(for: [1, 5, 6]).keys), [1, 5, 6])

        service.watchedAssetIds = [5]
        await service.load(for: [buy], assets: [:])
        XCTAssertEqual(Set(phone.latestPrices(for: [1, 5, 6]).keys), [1, 5])
    }

    // MARK: - Ceny během dne (graf 1D)

    // Sklad nahradí ceny během dne aktiva celé (server drží jen poslední den) a smaže
    // je s ostatními cenami aktiva, které uživatel už nemá.
    func testIntradayPricesAreReplaced() {
        let cache = MarketDataCache(inMemory: true)
        let friday = [intradayPoint(1, minutes: 0, price: 10), intradayPoint(1, minutes: 15, price: 11)]
        let monday = [intradayPoint(1, minutes: 3 * 24 * 60, price: 12)]

        cache.replaceIntradayPrices(friday + [intradayPoint(2, minutes: 0, price: 50)], for: [1, 2])
        XCTAssertEqual(cache.intradayPrices(for: [1])[1], friday)

        cache.replaceIntradayPrices(monday, for: [1])
        XCTAssertEqual(cache.intradayPrices(for: [1, 2])[1], monday)
        XCTAssertEqual(cache.intradayPrices(for: [1, 2])[2]?.count, 1)

        cache.deletePrices(exceptFor: [1])
        XCTAssertNil(cache.intradayPrices(for: [1, 2])[2])
    }

    // Graf 1D: tabulka se čte nejvýš jednou za 15 minut, serverová funkce se volá pro
    // aktivum bez cen a jednou denně pro ostatní (aby je plánovač ukládal dál).
    func testIntradayLoadAsksServerOnlyWhenNeeded() async throws {
        let provider = IntradayPriceProvider(table: [intradayPoint(1, minutes: 0, price: 10)],
                                             lastDay: [intradayPoint(2, minutes: 0, price: 50),
                                                       intradayPoint(2, minutes: 15, price: 51)])
        let phone = MarketDataCache(inMemory: true)
        let service = MarketDataService(priceProvider: provider, cache: phone)

        let first = try await service.loadIntraday(for: [1, 2], isTracked: true)
        XCTAssertEqual(first[1]?.count, 1)
        XCTAssertEqual(first[2]?.count, 2)
        XCTAssertEqual(provider.tableCallCount, 1)
        XCTAssertEqual(provider.requestedIds, [[1, 2]])
        XCTAssertEqual(phone.intradayPrices(for: [1, 2])[2]?.count, 2)

        // Podruhé do 15 minut: jen z telefonu.
        _ = try await service.loadIntraday(for: [1, 2], isTracked: true)
        XCTAssertEqual(provider.tableCallCount, 1)

        // Stažení dolů: tabulka znovu, funkce ne (obě aktiva už ceny mají a dnes se o ně žádalo).
        _ = try await service.loadIntraday(for: [1, 2], isTracked: true, force: true)
        XCTAssertEqual(provider.tableCallCount, 2)
        XCTAssertEqual(provider.requestedIds.count, 1)
    }

    // MARK: - Pomocné funkce

    // Cena během dne: minutes = kolik minut po 4. 12. 2026 8:00 UTC.
    private func intradayPoint(_ assetId: Int, minutes: Int, price: Decimal) -> IntradayPoint {
        IntradayPoint(assetId: assetId, time: Date(timeIntervalSince1970: 1_796_371_200 + TimeInterval(minutes * 60)),
                      price: price)
    }

    // Zdroj cen s danými řádky; počítá, kolikrát se aplikace ptala na poslední ceny
    // a od kterého dne chtěla historii.
    private final class HistoryPriceProvider: PriceProvider {
        let rows: [PricePoint]
        private(set) var recentCallCount = 0
        private(set) var historyStarts: [Date] = []

        init(rows: [PricePoint]) {
            self.rows = rows
        }

        func recentPrices(for assetIds: [Int], since: Date) async throws -> [PricePoint] {
            recentCallCount += 1
            return rows.filter { assetIds.contains($0.assetId) && $0.priceDate >= since }
        }

        func priceHistory(for assetIds: [Int], from: Date) async throws -> [PricePoint] {
            historyStarts.append(from)
            return rows.filter { assetIds.contains($0.assetId) && $0.priceDate >= from }
        }

        func intradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
            []
        }

        func requestIntradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
            []
        }
    }

    // Zdroj cen, který žádnou cenu nemá a počítá, kolikrát se ho aplikace zeptala.
    private final class EmptyPriceProvider: PriceProvider {
        private(set) var callCount = 0

        func recentPrices(for assetIds: [Int], since: Date) async throws -> [PricePoint] {
            callCount += 1
            return []
        }

        func priceHistory(for assetIds: [Int], from: Date) async throws -> [PricePoint] {
            []
        }

        func intradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
            []
        }

        func requestIntradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
            []
        }
    }

    // Zdroj cen během dne jako na serveru: tabulka má ceny jen pro aktiva, o která
    // se už někdo žádal; serverová funkce chybějící aktivum doplní. Počítá dotazy.
    private final class IntradayPriceProvider: PriceProvider {
        private var table: [IntradayPoint]
        private let lastDay: [IntradayPoint]       // co funkce doplní chybějícímu aktivu
        private(set) var tableCallCount = 0
        private(set) var requestedIds: [[Int]] = []

        init(table: [IntradayPoint], lastDay: [IntradayPoint]) {
            self.table = table
            self.lastDay = lastDay
        }

        func recentPrices(for assetIds: [Int], since: Date) async throws -> [PricePoint] { [] }
        func priceHistory(for assetIds: [Int], from: Date) async throws -> [PricePoint] { [] }

        func intradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
            tableCallCount += 1
            return table.filter { assetIds.contains($0.assetId) }
        }

        func requestIntradayPrices(for assetIds: [Int]) async throws -> [IntradayPoint] {
            requestedIds.append(assetIds)
            let stored = Set(table.map(\.assetId))
            table += lastDay.filter { assetIds.contains($0.assetId) && !stored.contains($0.assetId) }
            return table.filter { assetIds.contains($0.assetId) }
        }
    }

    private func rate(_ currency: String, _ date: String, _ value: String) -> ExchangeRate {
        ExchangeRate(currency: currency, rateDate: day(date), rate: Decimal(string: value) ?? 0)
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
