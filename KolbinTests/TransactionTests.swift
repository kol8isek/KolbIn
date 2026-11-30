import XCTest
@testable import Kolbin

// Testy transakcí: přesná čísla (Decimal) a data bez času z databáze, uložení,
// částky podle typu, kontrola formuláře, filtr a seskupení po měsících.
@MainActor
final class TransactionTests: XCTestCase {

    // MARK: - Čísla z databáze

    // Sloupce numeric přicházejí jako čísla v JSONu. Hodnota 0,1 se nesmí zkreslit
    // (přes Double by z ní bylo 0,1000000000000000055…). Kdyby test selhal, musely by
    // se sloupce načítat jako text (quantity::text) – viz CLAUDE.md.
    func testNumericDecodesExactlyIntoDecimal() throws {
        struct Row: Decodable {
            let quantity: Decimal
            let price: Decimal
            let fee: Decimal
        }
        let json = #"{"quantity": 0.1, "price": 232.15000000, "fee": 0.00012345}"#
        let row = try JSONDecoder().decode(Row.self, from: Data(json.utf8))

        XCTAssertEqual(row.quantity, Decimal(string: "0.1"))
        XCTAssertEqual(row.price, Decimal(string: "232.15"))
        XCTAssertEqual(row.fee, Decimal(string: "0.00012345"))
    }

    func testTransactionDecodesFromDatabaseRow() throws {
        let json = """
        {"id_transaction": 5, "id_portfolio": 1, "id_asset": null, "tx_type": "fee",
         "quantity": 0, "price_per_unit": 0, "fee": 38.5, "currency": "CZK",
         "trade_date": "2026-10-02", "id_external": null, "source": "manual",
         "imported_at": null, "note": "Konverze měny", "created_at": "2026-10-02T09:15:00Z"}
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let transaction = try decoder.decode(Transaction.self, from: Data(json.utf8))

        XCTAssertEqual(transaction.type, .fee)
        XCTAssertNil(transaction.assetId)
        XCTAssertEqual(transaction.fee, Decimal(string: "38.5"))
        XCTAssertEqual(DateOnly.string(from: transaction.tradeDate), "2026-10-02")
        XCTAssertEqual(transaction.note, "Konverze měny")
    }

    // Do databáze odchází datum jako text a čísla přesně, prázdné aktivum jako null.
    func testInputEncodesDateAsTextAndExactNumbers() throws {
        let input = TransactionInput(portfolioId: 1, assetId: nil, type: .fee, quantity: 0,
                                     pricePerUnit: 0, fee: Decimal(string: "0.1") ?? 0, currency: "CZK",
                                     tradeDate: try XCTUnwrap(DateOnly.date(from: "2026-10-21")), note: nil)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let json = String(decoding: try encoder.encode(input), as: UTF8.self)

        XCTAssertTrue(json.contains(#""trade_date":"2026-10-21""#))
        XCTAssertTrue(json.contains(#""fee":0.1,"#))
        XCTAssertTrue(json.contains(#""id_asset":null"#))
        XCTAssertFalse(json.contains("id_transaction"))
    }

    // MARK: - Částka podle typu

    func testAmountByType() {
        let buy = transaction(.buy, quantity: 12, price: 100, fee: 1)
        let sell = transaction(.sell, quantity: 2, price: 120, fee: 1)
        let dividend = transaction(.dividend, quantity: 1, price: 10, fee: Decimal(15) / 10)
        let fee = transaction(.fee, quantity: 0, price: 0, fee: 38)

        XCTAssertEqual(buy.amount, -1201)
        XCTAssertEqual(sell.amount, 239)
        XCTAssertEqual(dividend.amount, Decimal(85) / 10)
        XCTAssertEqual(fee.amount, -38)
    }

    // MARK: - Datum bez času

    func testDateOnlyRoundTripAndInvalidDates() throws {
        let date = try XCTUnwrap(DateOnly.date(from: "2026-10-21"))
        XCTAssertEqual(DateOnly.string(from: date), "2026-10-21")
        XCTAssertNil(DateOnly.date(from: "2026-02-30"))
        XCTAssertNil(DateOnly.date(from: "2026-13-01"))
        XCTAssertNil(DateOnly.date(from: "21. 10. 2026"))
    }

    // Nadpis měsíce v 1. pádě s velkým písmenem.
    func testMonthTitleIsCzechNominative() throws {
        let date = try XCTUnwrap(DateOnly.date(from: "2026-10-21"))
        XCTAssertEqual(DateOnly.monthTitle(date, locale: Locale(identifier: "cs_CZ")), "Říjen 2026")
    }

    // MARK: - Čísla z formuláře

    func testDecimalInputParsing() {
        XCTAssertEqual(DecimalInput.parse("232,15"), Decimal(string: "232.15"))
        XCTAssertEqual(DecimalInput.parse("0.004"), Decimal(string: "0.004"))
        XCTAssertEqual(DecimalInput.parse("1 000,5"), Decimal(string: "1000.5"))
        XCTAssertNil(DecimalInput.parse("12abc"))
        XCTAssertNil(DecimalInput.parse("1,2,3"))
        XCTAssertNil(DecimalInput.parse("-5"))
        XCTAssertNil(DecimalInput.parse(""))
    }

    func testDecimalInputTextUsesLocaleWithoutGrouping() throws {
        let czech = Locale(identifier: "cs_CZ")
        XCTAssertEqual(DecimalInput.text(try XCTUnwrap(Decimal(string: "1234.5")), locale: czech), "1234,5")
        XCTAssertEqual(DecimalInput.text(try XCTUnwrap(Decimal(string: "0.00012345")), locale: czech), "0,00012345")
    }

    // MARK: - Kontrola formuláře

    func testBuyIsSavedWithQuantityPriceAndFee() throws {
        var draft = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        draft.quantity = "12"
        draft.price = "232,15"
        draft.fee = "1"
        let input = try draft.validated()

        XCTAssertEqual(input.type, .buy)
        XCTAssertEqual(input.assetId, SampleData.assets[0].id)
        XCTAssertEqual(input.quantity, 12)
        XCTAssertEqual(input.pricePerUnit, Decimal(string: "232.15"))
        XCTAssertEqual(input.fee, 1)
        XCTAssertEqual(input.currency, "USD")
    }

    // Dividenda: 1 × hrubá částka, sražená daň do sloupce fee.
    func testDividendIsSavedAsOneTimesGrossAmount() throws {
        var draft = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        draft.type = .dividend
        draft.amount = "10"
        draft.tax = "1,5"
        let input = try draft.validated()

        XCTAssertEqual(input.quantity, 1)
        XCTAssertEqual(input.pricePerUnit, 10)
        XCTAssertEqual(input.fee, Decimal(string: "1.5"))
    }

    // Poplatek nemusí mít aktivum, částka je ve sloupci fee.
    func testFeeWithoutAssetIsAllowed() throws {
        var draft = TransactionDraft(portfolioId: 1)
        draft.type = .fee
        draft.amount = "38"
        draft.note = " Konverze měny "
        let input = try draft.validated()

        XCTAssertNil(input.assetId)
        XCTAssertEqual(input.quantity, 0)
        XCTAssertEqual(input.fee, 38)
        XCTAssertEqual(input.note, "Konverze měny")
    }

    func testInvalidDraftsGiveCzechErrors() {
        var noAsset = TransactionDraft(portfolioId: 1)
        noAsset.quantity = "1"
        noAsset.price = "1"
        XCTAssertEqual(validationError(noAsset), "Vyberte aktivum.")

        var zeroQuantity = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        zeroQuantity.quantity = "0"
        zeroQuantity.price = "1"
        XCTAssertEqual(validationError(zeroQuantity), "Zadejte počet kusů větší než nula.")

        var textPrice = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        textPrice.quantity = "1"
        textPrice.price = "abc"
        XCTAssertEqual(validationError(textPrice), "Zadejte cenu za kus jako číslo, třeba 12,5.")

        var future = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        future.quantity = "1"
        future.price = "1"
        future.tradeDate = DateOnly.today.addingTimeInterval(24 * 60 * 60)
        XCTAssertEqual(validationError(future), "Datum obchodu nesmí být v budoucnosti.")

        var taxTooHigh = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        taxTooHigh.type = .dividend
        taxTooHigh.amount = "10"
        taxTooHigh.tax = "11"
        XCTAssertEqual(validationError(taxTooHigh), "Sražená daň nemůže být vyšší než dividenda.")
    }

    // Oprava: formulář se předvyplní z transakce a uloží se stejné hodnoty.
    func testDraftFromTransactionKeepsValues() throws {
        let original = SampleData.transactions[0]
        let draft = TransactionDraft(transaction: original, asset: SampleData.assets[0])
        let input = try draft.validated()

        XCTAssertEqual(input.quantity, original.quantity)
        XCTAssertEqual(input.pricePerUnit, original.pricePerUnit)
        XCTAssertEqual(input.fee, original.fee)
        XCTAssertEqual(input.tradeDate, original.tradeDate)
    }

    // MARK: - Seznam transakcí

    func testFilterByTypeAndSearchText() {
        let assets = Dictionary(uniqueKeysWithValues: SampleData.assets.map { ($0.id, $0) })
        let all = SampleData.transactions.filter { $0.portfolioId == 1 }

        let dividends = TransactionsView.filtered(all, type: .dividend, searchText: "", assets: assets)
        XCTAssertEqual(dividends.map(\.id), [3])

        // Hledání bez ohledu na velká písmena a diakritiku: „konverze meny“ najde „Konverze měny“.
        let fees = TransactionsView.filtered(all, type: nil, searchText: "konverze meny", assets: assets)
        XCTAssertEqual(fees.map(\.id), [4])

        let apple = TransactionsView.filtered(all, type: nil, searchText: "apple", assets: assets)
        XCTAssertEqual(Set(apple.map(\.id)), [1, 3, 5])
    }

    func testTransactionsAreGroupedByMonthNewestFirst() {
        let sorted = TransactionService.sorted(SampleData.transactions.filter { $0.portfolioId == 1 })
        let groups = TransactionsView.groupedByMonth(sorted)

        XCTAssertEqual(groups.map { DateOnly.string(from: $0.month) }, ["2026-11-01", "2026-10-01", "2026-09-01"])
        XCTAssertEqual(groups[0].transactions.map(\.id), [5, 3])
        XCTAssertEqual(groups[1].transactions.map(\.id), [1, 4])
    }

    // MARK: - Pomocné funkce

    private func transaction(_ type: TransactionType, quantity: Decimal, price: Decimal, fee: Decimal) -> Transaction {
        Transaction(id: 1, portfolioId: 1, assetId: 1, type: type, quantity: quantity, pricePerUnit: price,
                    fee: fee, currency: "USD", tradeDate: DateOnly.today, externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: Date())
    }

    private func validationError(_ draft: TransactionDraft) -> String? {
        do {
            _ = try draft.validated()
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
