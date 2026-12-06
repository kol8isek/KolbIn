import XCTest
@testable import Kolbin

// Testy seznamů sledovaných (funkce 9): převod řádků z databáze, kontrola názvu,
// řádky seznamu s cenou v korunách, změnou za den a cenami za měsíc, řazení
// a to, že aktivum ve dvou seznamech je pořád jedno aktivum.
@MainActor
final class WatchlistTests: XCTestCase {

    // MARK: - Řádky z databáze

    func testWatchlistAndItemDecodeFromDatabaseRows() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let list = try decoder.decode(Watchlist.self, from: Data("""
        {"id_watchlist": 3, "user_id": "00000000-0000-0000-0000-000000000001", "name": "Technologie",
         "sort_order": 0, "created_at": "2026-12-06T10:15:03Z"}
        """.utf8))
        let item = try decoder.decode(WatchlistItem.self, from: Data("""
        {"id_watchlist": 3, "id_asset": 7, "sort_order": 0, "added_at": "2026-12-06T10:16:00Z"}
        """.utf8))

        XCTAssertEqual(list.id, 3)
        XCTAssertEqual(list.name, "Technologie")
        XCTAssertEqual(item.watchlistId, 3)
        XCTAssertEqual(item.assetId, 7)
    }

    // Při vkládání se posílají jen sloupce, které vyplňuje uživatel. user_id, id a data
    // doplní databáze.
    func testInputsContainOnlyFilledColumns() throws {
        let listJSON = try JSONSerialization.jsonObject(with: JSONEncoder().encode(WatchlistInput(name: "Evropa")))
        let itemJSON = try JSONSerialization.jsonObject(
            with: JSONEncoder().encode(WatchlistItemInput(watchlistId: 3, assetId: 7)))

        XCTAssertEqual(listJSON as? [String: String], ["name": "Evropa"])
        XCTAssertEqual(itemJSON as? [String: Int], ["id_watchlist": 3, "id_asset": 7])
    }

    // MARK: - Kontrola názvu

    func testNameValidation() {
        let existing = SampleData.watchlists   // „Technologie“ (id 1) a „Dlouhodobě“ (id 2)

        XCTAssertEqual(WatchlistService.validationError(for: WatchlistInput(name: ""), existing: existing,
                                                        editingId: nil),
                       "Zadejte název seznamu.")
        XCTAssertEqual(WatchlistService.validationError(for: WatchlistInput(name: String(repeating: "ř", count: 81)),
                                                        existing: existing, editingId: nil),
                       "Název může mít nejvýš 80 znaků.")
        XCTAssertNil(WatchlistService.validationError(for: WatchlistInput(name: String(repeating: "ř", count: 80)),
                                                      existing: existing, editingId: nil))
        // Stejný název bez ohledu na velká a malá písmena.
        XCTAssertEqual(WatchlistService.validationError(for: WatchlistInput(name: "technologie"),
                                                        existing: existing, editingId: nil),
                       WatchlistError.duplicateName.localizedDescription)
        // Přejmenování na vlastní název (jen jiná velikost písmen) není shoda.
        XCTAssertNil(WatchlistService.validationError(for: WatchlistInput(name: "TECHNOLOGIE"),
                                                      existing: existing, editingId: 1))
    }

    // MARK: - Aktivum ve více seznamech

    // Hotovo, když: přidání do druhého seznamu nevytvoří duplicitní záznam aktiva.
    // Apple je v ukázkových datech ve dvou seznamech: dvě položky, ale jedno aktivum.
    func testAssetInTwoListsIsOneAsset() {
        let service = WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                       assets: SampleData.assets)
        let technology = SampleData.watchlists[0]
        let longTerm = SampleData.watchlists[1]

        XCTAssertEqual(service.items.filter { $0.assetId == 1 }.count, 2)
        XCTAssertTrue(service.contains(1, in: technology))
        XCTAssertTrue(service.contains(1, in: longTerm))
        XCTAssertFalse(service.contains(14, in: longTerm))
        XCTAssertTrue(service.isWatched(1))
        XCTAssertFalse(service.isWatched(7))
        // Sledovaná aktiva: každé jednou.
        XCTAssertEqual(service.watchedAssetIds, [1, 10, 14])
        XCTAssertEqual(service.items(in: technology).map(\.assetId), [1, 14])
    }

    // Dokud se seznamy nenačetly, není jasné, co uživatel sleduje (úklid cen počká).
    func testWatchedAssetsAreUnknownBeforeLoad() {
        XCTAssertNil(WatchlistService().watchedAssetIds)
        XCTAssertEqual(WatchlistService(watchlists: [], items: [], assets: []).watchedAssetIds, [])
    }

    func testErrorMessages() {
        XCTAssertEqual(WatchlistError(URLError(.notConnectedToInternet)).localizedDescription,
                       "Nejste připojeni k internetu. Připojte se a zkuste to znovu.")
        XCTAssertEqual(WatchlistError(CancellationError()).localizedDescription,
                       "Něco se nepovedlo. Zkuste to prosím znovu.")
        XCTAssertEqual(WatchlistError(WatchlistError.alreadyInList).localizedDescription,
                       "Tahle firma už v seznamu je.")
    }

    // MARK: - Řádky seznamu

    // Cena v korunách kurzem ze dne poslední ceny, změna proti předchozímu obchodnímu dni
    // v měně aktiva a ceny za měsíc pro malý graf.
    func testEntryHasCzkPriceDailyChangeAndMonthPoints() throws {
        let apple = try XCTUnwrap(SampleData.assets.first { $0.id == 1 })
        let history = [
            PricePoint(assetId: 1, priceDate: day("2026-11-25"), closePrice: 225),
            PricePoint(assetId: 1, priceDate: day("2026-11-26"), closePrice: 230),
            PricePoint(assetId: 1, priceDate: day("2026-11-27"), closePrice: 23840 / 100),
        ]
        let prices = WatchlistPrices(latest: [1: history[2]], history: [1: history],
                                     converter: CurrencyConverter(rates: [
                                         ExchangeRate(currency: "USD", rateDate: day("2026-11-26"), rate: 23),
                                         ExchangeRate(currency: "USD", rateDate: day("2026-11-27"), rate: 2312 / 100),
                                     ]))
        let item = WatchlistItem(watchlistId: 1, assetId: 1, sortOrder: 0, addedAt: Date())

        let entry = try XCTUnwrap(WatchlistEntry.entries(items: [item], assets: [1: apple], prices: prices).first)

        XCTAssertEqual(entry.czkPrice, Decimal(string: "5511.808"))   // 238,40 × 23,12
        XCTAssertEqual(entry.dailyChange, (Decimal(23840) / 100 - 230) / 230)
        XCTAssertEqual(entry.monthPoints.map(\.value), [225, 230, Decimal(23840) / 100])
    }

    // Aktivum bez ceny má řádek bez ceny a změny. Položka, jejíž aktivum aplikace nezná,
    // se vynechá.
    func testEntryWithoutPriceAndUnknownAsset() throws {
        let amat = try XCTUnwrap(SampleData.assets.first { $0.id == 7 })
        let items = [WatchlistItem(watchlistId: 1, assetId: 7, sortOrder: 0, addedAt: Date()),
                     WatchlistItem(watchlistId: 1, assetId: 99, sortOrder: 0, addedAt: Date())]

        let entries = WatchlistEntry.entries(items: items, assets: [7: amat], prices: WatchlistPrices())

        XCTAssertEqual(entries.map(\.id), [7])
        XCTAssertNil(entries[0].czkPrice)
        XCTAssertNil(entries[0].dailyChange)
        XCTAssertTrue(entries[0].monthPoints.isEmpty)
    }

    // MARK: - Řazení

    func testSorting() {
        let entries = [
            entry(1, "Microsoft", change: Decimal(string: "0.004"), addedDay: 2),
            entry(2, "AMD", change: Decimal(string: "0.009"), addedDay: 3),
            entry(3, "Alphabet", change: Decimal(string: "0.009"), addedDay: 1),
            entry(4, "Tesla", change: Decimal(string: "-0.026"), addedDay: 5),
            entry(5, "Bez ceny", change: nil, addedDay: 4),
        ]

        // Největší růst nahoře, při shodě podle názvu, bez změny na konci.
        XCTAssertEqual(WatchlistSort.dailyChange.sorted(entries).map(\.asset.name),
                       ["Alphabet", "AMD", "Microsoft", "Tesla", "Bez ceny"])
        XCTAssertEqual(WatchlistSort.name.sorted(entries).map(\.asset.name),
                       ["Alphabet", "AMD", "Bez ceny", "Microsoft", "Tesla"])
        XCTAssertEqual(WatchlistSort.recentlyAdded.sorted(entries).map(\.asset.name),
                       ["Tesla", "Bez ceny", "AMD", "Microsoft", "Alphabet"])
    }

    // MARK: - Pomocné funkce

    private func entry(_ id: Int, _ name: String, change: Decimal?, addedDay: Int) -> WatchlistEntry {
        let asset = Asset(id: id, isin: nil, symbol: "A\(id)", name: name, assetType: .stock, currency: "USD",
                          exchange: "US", figi: nil, createdAt: Date())
        return WatchlistEntry(asset: asset, addedAt: day("2026-12-0\(addedDay)"), czkPrice: nil,
                              dailyChange: change, monthPoints: [])
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
