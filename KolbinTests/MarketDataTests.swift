import Supabase
import XCTest
@testable import Kolbin

// Testy tržních dat ze serveru: převod odpovědí serverových funkcí, čerstvost cen
// a české hlášky ze serveru.
@MainActor
final class MarketDataTests: XCTestCase {

    // MARK: - Čerstvost cen

    func testMissingOrTestPriceNeedsUpdate() {
        let now = Date()
        XCTAssertTrue(SupabasePriceProvider.needsUpdate(nil, now: now))
        XCTAssertTrue(SupabasePriceProvider.needsUpdate(price(fetchedMinutesAgo: 1, source: "test"), now: now))
    }

    // Cena je čerstvá 15 minut od stažení.
    func testPriceIsFreshForFifteenMinutes() {
        let now = Date()
        XCTAssertFalse(SupabasePriceProvider.needsUpdate(price(fetchedMinutesAgo: 5, source: "eodhd"), now: now))
        XCTAssertTrue(SupabasePriceProvider.needsUpdate(price(fetchedMinutesAgo: 20, source: "eodhd"), now: now))
    }

    // MARK: - Odpovědi serveru

    // Řádek z tabulky price_history má i čas stažení a zdroj.
    func testPriceRowDecodesFetchedAtAndSource() throws {
        let json = #"{"id_asset": 1, "price_date": "2026-12-01", "close_price": 350.795, "fetched_at": "2026-12-01T16:05:00Z", "source": "eodhd"}"#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let price = try decoder.decode(PricePoint.self, from: Data(json.utf8))

        XCTAssertEqual(price.closePrice, Decimal(string: "350.795"))
        XCTAssertEqual(price.source, "eodhd")
        XCTAssertNotNil(price.fetchedAt)
    }

    // Odpověď funkce prices čas stažení ani zdroj nemá.
    func testPriceFromFunctionDecodesWithoutFetchedAt() throws {
        let json = #"{"id_asset": 14, "price_date": "2026-12-01", "close_price": 60883.5703125}"#
        let price = try JSONDecoder().decode(PricePoint.self, from: Data(json.utf8))

        XCTAssertEqual(price.closePrice, Decimal(string: "60883.5703125"))
        XCTAssertNil(price.fetchedAt)
        XCTAssertNil(price.source)
    }

    func testExchangeSearchResultDecodes() throws {
        let json = #"{"code": "NVDA", "exchange": "US", "name": "NVIDIA Corporation", "asset_type": "stock", "currency": "USD", "isin": "US67066G1040"}"#
        let result = try JSONDecoder().decode(ExchangeSearchResult.self, from: Data(json.utf8))

        XCTAssertEqual(result.id, "NVDA.US")
        XCTAssertEqual(result.assetType, .stock)
        XCTAssertEqual(result.isin, "US67066G1040")
    }

    // Česká hláška ze serverové funkce (např. vyčerpaný limit) se ukáže uživateli.
    func testServerMessageIsShownToUser() {
        let data = Data(#"{"error": "Dnešní limit hledání na burzách je vyčerpaný. Zkuste to prosím zítra."}"#.utf8)
        let error = AssetSearchError(FunctionsError.httpError(code: 429, data: data))
        XCTAssertEqual(error.localizedDescription, "Dnešní limit hledání na burzách je vyčerpaný. Zkuste to prosím zítra.")
        XCTAssertEqual(AssetSearchError(URLError(.notConnectedToInternet)).localizedDescription,
                       "Nejste připojeni k internetu. Připojte se a zkuste to znovu.")
    }

    // MARK: - Pomocné funkce

    private func price(fetchedMinutesAgo minutes: Double, source: String) -> PricePoint {
        PricePoint(assetId: 1, priceDate: DateOnly.today, closePrice: 100,
                   fetchedAt: Date().addingTimeInterval(-minutes * 60), source: source)
    }
}
