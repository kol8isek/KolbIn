import XCTest
@testable import Kolbin

// Testy účtů: převod řádku z databáze, data pro uložení, kontrola formuláře,
// zkratka do loga a český tvar slova podle počtu.
@MainActor
final class PortfolioTests: XCTestCase {

    // MARK: - Řádek z databáze

    // Řádek tak, jak ho posílá databáze: názvy sloupců snake_case, prázdný broker jako null.
    func testPortfolioDecodesFromDatabaseRow() throws {
        let json = """
        {"id_portfolio": 7, "user_id": "00000000-0000-0000-0000-000000000001",
         "id_broker": null, "name": "Moje akcie", "base_currency": "EUR",
         "sort_order": 0, "created_at": "2026-11-29T20:15:03Z", "note": "Dlouhodobě"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let portfolio = try decoder.decode(Portfolio.self, from: Data(json.utf8))

        XCTAssertEqual(portfolio.id, 7)
        XCTAssertNil(portfolio.brokerId)
        XCTAssertEqual(portfolio.name, "Moje akcie")
        XCTAssertEqual(portfolio.baseCurrency, "EUR")
        XCTAssertEqual(portfolio.note, "Dlouhodobě")
    }

    // Do databáze se posílají jen sloupce, které vyplňuje uživatel. Prázdný broker
    // a popis musí odejít jako null, jinak by je úprava účtu nesmazala.
    func testInputSendsEmptyBrokerAndNoteAsNull() throws {
        let input = PortfolioInput(name: "XTB", brokerId: nil, baseCurrency: "CZK", note: nil)
        let data = try JSONEncoder().encode(input)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(Set(object.keys), ["name", "id_broker", "base_currency", "note"])
        XCTAssertTrue(object["id_broker"] is NSNull)
        XCTAssertTrue(object["note"] is NSNull)
    }

    // MARK: - Kontrola formuláře

    func testEmptyNameIsRejected() {
        let input = PortfolioInput(name: "", brokerId: nil, baseCurrency: "CZK", note: nil)
        XCTAssertEqual(PortfolioService.validationError(for: input, existing: [], editingId: nil),
                       "Zadejte název účtu.")
    }

    func testTooLongNameAndNoteAreRejected() {
        let longName = PortfolioInput(name: String(repeating: "a", count: 81), brokerId: nil,
                                      baseCurrency: "CZK", note: nil)
        XCTAssertEqual(PortfolioService.validationError(for: longName, existing: [], editingId: nil),
                       "Název může mít nejvýš 80 znaků.")

        let longNote = PortfolioInput(name: "XTB", brokerId: nil, baseCurrency: "CZK",
                                      note: String(repeating: "a", count: 256))
        XCTAssertEqual(PortfolioService.validationError(for: longNote, existing: [], editingId: nil),
                       "Popis může mít nejvýš 255 znaků.")

        // 41 emoji s barvou pleti: pro Swift 41 znaků, pro databázi 82 – název se nevejde.
        let emojiName = PortfolioInput(name: String(repeating: "👍🏽", count: 41), brokerId: nil,
                                       baseCurrency: "CZK", note: nil)
        XCTAssertEqual(PortfolioService.validationError(for: emojiName, existing: [], editingId: nil),
                       "Název může mít nejvýš 80 znaků.")
    }

    // Stejný název nejde použít dvakrát, ani když se liší jen velkými písmeny.
    func testDuplicateNameIsRejectedIgnoringCase() {
        let input = PortfolioInput(name: "xtb", brokerId: 1, baseCurrency: "CZK", note: nil)
        XCTAssertEqual(PortfolioService.validationError(for: input, existing: SampleData.portfolios, editingId: nil),
                       "Účet s tímto názvem už máte. Zvolte jiný název.")
    }

    // Při úpravě účtu se jeho vlastní název za shodu nepočítá.
    func testEditedPortfolioMayKeepItsName() {
        let xtb = SampleData.portfolios[0]
        let input = PortfolioInput(name: xtb.name, brokerId: xtb.brokerId, baseCurrency: "EUR", note: nil)
        XCTAssertNil(PortfolioService.validationError(for: input, existing: SampleData.portfolios, editingId: xtb.id))
    }

    // MARK: - Popisek a logo

    // V popisku je broker jen tehdy, když se účet jmenuje jinak než broker.
    func testDetailPartsShowBrokerOnlyWhenNameDiffers() {
        let xtb = SampleData.portfolios[0]
        let broker = SampleData.brokers[0]
        XCTAssertEqual(xtb.detailParts(broker: broker), ["Akcie a ETF", "CZK"])

        let renamed = Portfolio(id: 9, userId: xtb.userId, brokerId: broker.id, name: "Dlouhodobé",
                                baseCurrency: "CZK", sortOrder: 0, createdAt: xtb.createdAt, note: nil)
        XCTAssertEqual(renamed.detailParts(broker: broker), ["XTB", "CZK"])
    }

    func testLogoAbbreviation() {
        XCTAssertEqual(logoAbbreviation(for: "XTB"), "XTB")
        XCTAssertEqual(logoAbbreviation(for: "Trading 212"), "T212")
        XCTAssertEqual(logoAbbreviation(for: "Interactive Brokers"), "IB")
        XCTAssertEqual(logoAbbreviation(for: "Coinbase"), "C")
        XCTAssertEqual(logoAbbreviation(for: "moje dlouhodobé akcie"), "MDA")
        XCTAssertEqual(logoAbbreviation(for: ""), "?")
    }

    // MARK: - Tvar slova podle počtu

    func testCzechPlural() {
        let word = { (count: Int) in czechPlural(count, one: "účet", few: "účty", many: "účtů") }
        XCTAssertEqual(word(0), "účtů")
        XCTAssertEqual(word(1), "účet")
        XCTAssertEqual(word(2), "účty")
        XCTAssertEqual(word(4), "účty")
        XCTAssertEqual(word(5), "účtů")
        XCTAssertEqual(word(21), "účtů")
        XCTAssertEqual(word(22), "účtů")
    }
}
