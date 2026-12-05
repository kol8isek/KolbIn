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

    // Dnešek je půlnoc v UTC a má stejný den jako kalendář telefonu.
    func testTodayIsMidnightOfTheLocalDay() {
        let today = DateOnly.calendar.dateComponents([.year, .month, .day, .hour], from: DateOnly.today)
        let local = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: Date())
        XCTAssertEqual(today.year, local.year)
        XCTAssertEqual(today.month, local.month)
        XCTAssertEqual(today.day, local.day)
        XCTAssertEqual(today.hour, 0)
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

    // Sloupec numeric(18,8) uloží nejvýš 8 desetinných míst a 10 číslic před čárkou.
    func testDecimalSizeMustFitDatabaseColumn() throws {
        func problem(_ text: String) throws -> DecimalInput.SizeProblem? {
            DecimalInput.sizeProblem(try XCTUnwrap(Decimal(string: text)), precision: 18, scale: 8)
        }
        XCTAssertNil(try problem("0.12345678"))
        XCTAssertNil(try problem("9999999999.99999999"))
        XCTAssertEqual(try problem("0.123456789"), .tooManyDecimals)
        XCTAssertEqual(try problem("10000000000"), .tooLarge)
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

    // Čísla, která by se nevešla do sloupců tabulky transaction, formulář odmítne
    // s vysvětlením (databáze by je jinak zaokrouhlila nebo uložení odmítla).
    func testNumbersMustFitTransactionColumns() {
        var manyDecimals = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        manyDecimals.quantity = "0,123456789"
        manyDecimals.price = "1"
        XCTAssertEqual(validationError(manyDecimals), "Zadejte počet kusů s nejvýš 8 desetinnými místy.")

        var hugePrice = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        hugePrice.quantity = "1"
        hugePrice.price = "12345678901"
        XCTAssertEqual(validationError(hugePrice), "Zadejte menší cenu za kus.")

        var preciseFee = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        preciseFee.quantity = "1"
        preciseFee.price = "1"
        preciseFee.fee = "0,1234567"
        XCTAssertEqual(validationError(preciseFee), "Poplatek může mít nejvýš 6 desetinných míst.")

        // Počet kusů smí mít až 16 číslic před čárkou (numeric(24,8)), cena jen 10.
        var manyShares = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        manyShares.quantity = "1234567890123"
        manyShares.price = "0,00000001"
        XCTAssertNil(validationError(manyShares))
    }

    // Délka popisu se počítá jako v databázi: emoji s barvou pleti jsou dva znaky.
    func testNoteLengthIsCountedLikeDatabase() {
        var draft = TransactionDraft(portfolioId: 1, asset: SampleData.assets[0])
        draft.quantity = "1"
        draft.price = "1"
        draft.note = String(repeating: "👍🏽", count: 128) // pro Swift 128 znaků, pro databázi 256
        XCTAssertEqual(validationError(draft), "Popis může mít nejvýš 255 znaků.")

        draft.note = String(repeating: "a", count: 255)
        XCTAssertNil(validationError(draft))
    }

    // Formulář pozná neuložené změny porovnáním s původní transakcí.
    func testDraftDetectsChanges() {
        let original = TransactionDraft(transaction: SampleData.transactions[0], asset: SampleData.assets[0])
        var edited = original
        XCTAssertEqual(edited, original)
        edited.fee = "5"
        XCTAssertNotEqual(edited, original)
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

    // „Vlastníte 20 ks“ v hledání: nákupy − prodeje v každém účtu, nejméně nula.
    // Na kurzech nezávisí (transakce v dolarech se započítají i bez kurzu).
    func testHeldQuantityAcrossAccounts() throws {
        let date = try XCTUnwrap(DateOnly.date(from: "2026-11-02"))
        func make(_ id: Int, portfolio: Int, _ type: TransactionType, _ quantity: Decimal) -> Transaction {
            Transaction(id: id, portfolioId: portfolio, assetId: 1, type: type, quantity: quantity,
                        pricePerUnit: 100, fee: 0, currency: "USD", tradeDate: date, externalId: nil,
                        source: .manual, importedAt: nil, note: nil, createdAt: date)
        }
        let service = TransactionService(transactions: [
            make(1, portfolio: 1, .buy, 12),
            make(2, portfolio: 1, .sell, 2),
            make(3, portfolio: 2, .buy, 10),
            make(4, portfolio: 3, .sell, 5),   // prodej bez nákupu účet do záporu nedostane
        ], assets: SampleData.assets)

        XCTAssertEqual(service.heldQuantity(of: 1), 20)
        XCTAssertEqual(service.heldQuantity(of: 999), 0)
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
