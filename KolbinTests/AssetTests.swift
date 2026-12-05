import SwiftUI
import XCTest
@testable import Kolbin

// Testy aktiv: převod řádku z databáze, ticker pro zobrazení, úprava hledaného textu,
// řazení výsledků a zvýraznění shody v názvu.
@MainActor
final class AssetTests: XCTestCase {

    // MARK: - Řádek z databáze

    // Kryptoměna: bez ISINu, typ z výčtu asset_type.
    func testAssetDecodesFromDatabaseRow() throws {
        let json = """
        {"id_asset": 14, "isin": null, "symbol": "BTC-USD", "name": "Bitcoin",
         "asset_type": "crypto", "currency": "USD", "exchange": "CC", "figi": null,
         "created_at": "2026-11-29T20:15:03Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let asset = try decoder.decode(Asset.self, from: Data(json.utf8))

        XCTAssertEqual(asset.id, 14)
        XCTAssertNil(asset.isin)
        XCTAssertEqual(asset.assetType, .crypto)
        XCTAssertEqual(asset.exchange, "CC")
    }

    // MARK: - Ticker pro zobrazení

    func testDisplaySymbolDropsCurrencyOnlyForCrypto() {
        XCTAssertEqual(asset(symbol: "BTC-USD", type: .crypto).displaySymbol, "BTC")
        XCTAssertEqual(asset(symbol: "AAPL", type: .stock).displaySymbol, "AAPL")
        // Pomlčka v tickeru akcie (Berkshire Hathaway B) zůstane.
        XCTAssertEqual(asset(symbol: "BRK-B", type: .stock).displaySymbol, "BRK-B")
    }

    // MARK: - Hledaný text

    func testSearchTextTrimsAndRemovesReservedCharacters() {
        XCTAssertEqual(AssetService.searchText(from: "  appl "), "appl")
        XCTAssertEqual(AssetService.searchText(from: "a,b(c)*%"), "abc")
        XCTAssertEqual(AssetService.searchText(from: "S&P 500"), "S&P 500")
        XCTAssertNil(AssetService.searchText(from: "   "))
        XCTAssertNil(AssetService.searchText(from: "(*)"))
    }

    // MARK: - Řazení výsledků

    // Databáze vrací výsledky podle názvu. Nahoru má jít přesný ticker nebo ISIN,
    // pak ticker od začátku, pak název od začátku, nakonec ostatní.
    func testResultsAreSortedByRelevance() {
        let alphabet = asset(symbol: "GOOGL", name: "Alphabet Inc. Class A")
        let apple = asset(symbol: "AAPL", name: "Apple Inc.", isin: "US0378331005")
        let pineapple = asset(symbol: "PNPL", name: "Pineapple Holdings")
        let applied = asset(symbol: "AMAT", name: "Applied Materials Inc.")
        let byName = [alphabet, apple, applied, pineapple]

        XCTAssertEqual(AssetService.sortedByRelevance(byName, for: "aapl").first, apple)
        XCTAssertEqual(AssetService.sortedByRelevance(byName, for: "US0378331005").first, apple)
        // Oba názvy začínají „appl“ – zůstanou v pořadí podle názvu, „Pineapple“ až za nimi.
        XCTAssertEqual(AssetService.sortedByRelevance(byName, for: "appl").map(\.symbol),
                       ["AAPL", "AMAT", "GOOGL", "PNPL"])
    }

    // Diakritika ani velikost písmen nerozhodují, stejně jako v databázi:
    // „ceska“ je začátek názvu „Česká zbrojovka“.
    func testRelevanceIgnoresDiacritics() {
        let fund = asset(symbol: "FCS", name: "Fond České spořitelny")
        let zbrojovka = asset(symbol: "CZG", name: "Česká zbrojovka Group")
        XCTAssertEqual(AssetService.sortedByRelevance([fund, zbrojovka], for: "ceska").first, zbrojovka)
    }

    // MARK: - Zvýraznění shody

    func testMatchIsHighlightedIgnoringCaseAndDiacritics() {
        XCTAssertEqual(highlightedPart(of: "Apple Inc.", matching: "appl"), "Appl")
        XCTAssertEqual(highlightedPart(of: "ČEZ a.s.", matching: "cez"), "ČEZ")
        XCTAssertNil(highlightedPart(of: "Bitcoin", matching: "eth"))
    }

    // Při hledání podle ISINu je ve druhém řádku ISIN, jinak typ aktiva.
    func testResultDetailsShowIsinWhenFoundByIsin() {
        let msciWorld = asset(symbol: "EUNL", isin: "IE00B4L5Y983", type: .etf)
        XCTAssertEqual(AssetSearchRow.details(for: msciWorld, searchedText: "ie00b"), "EUNL · IE00B4L5Y983")
        XCTAssertEqual(AssetSearchRow.details(for: msciWorld, searchedText: "world"), "EUNL · ETF")
    }

    // MARK: - Pomocné funkce

    private func asset(symbol: String, name: String = "Test", isin: String? = nil,
                       type: AssetType = .stock) -> Asset {
        Asset(id: symbol.hashValue, isin: isin, symbol: symbol, name: name, assetType: type,
              currency: "USD", exchange: "US", figi: nil, createdAt: Date())
    }

    // Část názvu, která je obarvená, nebo nil, když není obarvené nic.
    private func highlightedPart(of name: String, matching text: String) -> String? {
        let attributed = AssetSearchRow.highlighted(name, matching: text)
        guard let run = attributed.runs.first(where: { $0.foregroundColor != nil }) else {
            return nil
        }
        return String(attributed[run.range].characters)
    }
}
