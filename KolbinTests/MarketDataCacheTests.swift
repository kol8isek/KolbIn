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

    // MARK: - Pomocné funkce

    private func rate(_ currency: String, _ date: String, _ value: String) -> ExchangeRate {
        ExchangeRate(currency: currency, rateDate: day(date), rate: Decimal(string: value) ?? 0)
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
