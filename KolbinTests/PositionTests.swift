import XCTest
@testable import Kolbin

// Testy výpočtů: přepočet měn kurzem ČNB, pozice (vážený průměr, prodej), realizovaný
// zisk, dividendy, poplatky a hodnota účtu v korunách.
@MainActor
final class PositionTests: XCTestCase {

    // MARK: - Přepočet měn

    func testCzkIsNotConverted() {
        let converter = CurrencyConverter(rates: [])
        XCTAssertEqual(converter.czk(100, currency: "CZK", on: day("2026-11-20")), 100)
    }

    func testAmountIsConvertedWithRateOfTheDay() {
        let converter = CurrencyConverter(rates: [rate("USD", "2026-11-19", "22"), rate("USD", "2026-11-20", "23")])
        XCTAssertEqual(converter.czk(10, currency: "USD", on: day("2026-11-20")), 230)
    }

    // 21. a 22. 11. 2026 je víkend – platí páteční kurz.
    func testWeekendUsesLastPreviousRate() {
        let converter = CurrencyConverter(rates: [rate("USD", "2026-11-20", "23"), rate("USD", "2026-11-23", "24")])
        XCTAssertEqual(converter.czk(10, currency: "USD", on: day("2026-11-22")), 230)
    }

    // Některé měny mají kurz za 100 jednotek: CZK = částka × rate / amount.
    func testRateForHundredUnits() {
        let converter = CurrencyConverter(rates: [rate("JPY", "2026-11-20", "15", amount: 100)])
        XCTAssertEqual(converter.czk(1000, currency: "JPY", on: day("2026-11-20")), 150)
    }

    // Pence (GBX, londýnská burza) se přepočítají přes libru: 2 500 pencí = 25 GBP.
    func testPenceAreConvertedThroughPound() {
        let converter = CurrencyConverter(rates: [rate("GBP", "2026-11-20", "28")])
        XCTAssertEqual(converter.czk(2500, currency: "GBX", on: day("2026-11-20")), 700)
    }

    // Agorot (ILA, Tel Aviv) a centy (ZAC, Johannesburg) se počítají přes hlavní měnu stejně jako pence.
    func testOtherSubunitsAreConvertedThroughMainCurrency() {
        let converter = CurrencyConverter(rates: [rate("ILS", "2026-11-20", "6"), rate("ZAR", "2026-11-20", "1.2")])
        XCTAssertEqual(converter.czk(1000, currency: "ILA", on: day("2026-11-20")), 60)
        XCTAssertEqual(converter.czk(1000, currency: "ZAC", on: day("2026-11-20")), 12)
        XCTAssertEqual(CurrencyConverter.cnbCurrency(for: "GBX"), "GBP")
        XCTAssertEqual(CurrencyConverter.cnbCurrency(for: "USD"), "USD")
    }

    func testMissingRateReturnsNil() {
        let converter = CurrencyConverter(rates: [rate("USD", "2026-11-20", "23")])
        XCTAssertNil(converter.czk(10, currency: "USD", on: day("2026-11-19")))
        XCTAssertNil(converter.czk(10, currency: "EUR", on: day("2026-11-20")))
    }

    // MARK: - Pozice

    // Nákup přepočítá průměrnou cenu váženým průměrem.
    func testBuysGiveWeightedAveragePrice() {
        let summary = calculate([
            buy("2026-11-02", quantity: 10, price: 100),
            buy("2026-11-03", quantity: 30, price: 200),
        ])
        let position = summary.positions[0]
        XCTAssertEqual(position.quantity, 40)
        XCTAssertEqual(position.averagePrice, 175)   // (10 × 100 + 30 × 200) / 40
    }

    // Poplatek za nákup je součást pořizovací ceny.
    func testBuyFeeIsPartOfAveragePrice() {
        let summary = calculate([buy("2026-11-02", quantity: 10, price: 100, fee: 10)])
        XCTAssertEqual(summary.positions[0].averagePrice, 101)
    }

    // Prodej sníží počet kusů, ale průměrnou cenu zbytku nezmění.
    func testSellKeepsAveragePriceOfRemainder() {
        let summary = calculate([
            buy("2026-11-02", quantity: 10, price: 100),
            buy("2026-11-03", quantity: 10, price: 200),
            sell("2026-11-04", quantity: 5, price: 300, fee: 10),
        ])
        let position = summary.positions[0]
        XCTAssertEqual(position.quantity, 15)
        XCTAssertEqual(position.averagePrice, 150)
        XCTAssertEqual(position.costBasis, 2250)
        // 5 × 300 − 10 − 5 × 150
        XCTAssertEqual(summary.realizedProfit, 740)
    }

    // Úplně prodané aktivum už mezi pozicemi není, jeho zisk zůstane v realizovaném.
    func testFullySoldAssetIsNotAPosition() {
        let summary = calculate([
            buy("2026-11-02", quantity: 2, price: 100),
            sell("2026-11-05", quantity: 2, price: 150),
        ])
        XCTAssertTrue(summary.positions.isEmpty)
        XCTAssertEqual(summary.realizedProfit, 100)
    }

    // Prodej víc kusů, než se drží, se označí a pozice nejde do záporu.
    func testOversellIsMarked() {
        let summary = calculate([
            buy("2026-11-02", quantity: 1, price: 100),
            sell("2026-11-05", quantity: 3, price: 150),
        ])
        XCTAssertEqual(summary.positions.count, 1)
        XCTAssertTrue(summary.positions[0].hasOversell)
        XCTAssertEqual(summary.positions[0].quantity, 0)
        // Do zisku jde jen kus, který uživatel měl: 150 − 100. Zbylé dva kusy ne.
        XCTAssertEqual(summary.realizedProfit, 50)
    }

    // Prodej aktiva, které uživatel vůbec nemá, zisk nezmění.
    func testSellWithoutAnyBuyHasNoProfit() {
        let summary = calculate([sell("2026-11-05", quantity: 2, price: 150)])
        XCTAssertTrue(summary.positions[0].hasOversell)
        XCTAssertEqual(summary.realizedProfit, 0)
    }

    // Import zapíše víc transakcí ve stejném okamžiku. Ve stejném dni pak rozhoduje id,
    // takže se nákup započítá před prodejem, i když v poli přijdou obráceně.
    func testSameDayOrderFollowsId() {
        let createdAt = Date()
        let firstBuy = buy("2026-11-02", quantity: 1, price: 100)
        let thenSell = sell("2026-11-02", quantity: 1, price: 120)
        let imported = [thenSell, firstBuy].map { withCreatedAt($0, createdAt) }
        let summary = calculate(imported)

        XCTAssertTrue(summary.positions.isEmpty)
        XCTAssertEqual(summary.realizedProfit, 20)
        // V seznamu je naopak poslední zapsaná nahoře.
        XCTAssertEqual(TransactionService.sorted(imported).map(\.type), [.sell, .buy])
    }

    // Datum obchodu nemá čas. Prodej zapsaný před nákupem téhož dne proto počká
    // na nákup, místo aby byl prodejem kusů, které uživatel nemá.
    func testSameDaySellWaitsForLaterBuy() {
        let summary = calculate([
            sell("2026-11-02", quantity: 10, price: 120),
            buy("2026-11-02", quantity: 10, price: 100),
        ])
        XCTAssertTrue(summary.positions.isEmpty)
        XCTAssertEqual(summary.realizedProfit, 200)
    }

    // Nákup až další den prodej nezachrání – ten zůstane označený jako prodej navíc.
    func testSellIsNotCoveredByNextDayBuy() {
        let summary = calculate([
            sell("2026-11-02", quantity: 1, price: 120),
            buy("2026-11-03", quantity: 1, price: 100),
        ])
        XCTAssertTrue(summary.positions[0].hasOversell)
        XCTAssertEqual(summary.positions[0].quantity, 1)
        XCTAssertEqual(summary.realizedProfit, 0)
    }

    // MARK: - Více účtů a roky

    // Každý účet má vlastní průměrnou cenu. Prodej v účtu 1 se počítá s průměrem
    // účtu 1 (100 Kč), ne se společným průměrem obou účtů (150 Kč).
    func testAccountsAreCalculatedSeparatelyAndCombined() {
        let transactions = [
            buy("2026-11-02", quantity: 10, price: 100),
            sell("2026-11-03", quantity: 5, price: 120),
            inPortfolio(2, buy("2026-11-02", quantity: 10, price: 200)),
        ]
        let summaries = PositionCalculator.summaries(transactions: transactions,
                                                     assets: [Self.cez.id: Self.cez], prices: [:],
                                                     converter: CurrencyConverter(rates: []))
        XCTAssertEqual(summaries[1]?.realizedProfit, 100)   // 5 × (120 − 100)
        XCTAssertEqual(summaries[2]?.invested, 2000)

        let total = PositionCalculator.combined(Array(summaries.values))
        XCTAssertEqual(total.realizedProfit, 100)
        XCTAssertEqual(total.invested, 2500)                // 5 × 100 + 10 × 200
        XCTAssertEqual(total.heldPositionCount, 2)          // stejné aktivum ve dvou účtech
    }

    // Všechny pozice: stejné aktivum ve dvou účtech je jedna pozice se součtem kusů,
    // pořizovací ceny i hodnoty; průměrná cena je vážený průměr obou účtů.
    func testSameAssetInTwoAccountsIsMerged() {
        let transactions = [
            buy("2026-11-02", quantity: 10, price: 100),
            inPortfolio(2, buy("2026-11-02", quantity: 30, price: 200)),
        ]
        let price = PricePoint(assetId: Self.cez.id, priceDate: day("2026-11-20"), closePrice: 300)
        let summaries = PositionCalculator.summaries(transactions: transactions,
                                                     assets: [Self.cez.id: Self.cez], prices: [Self.cez.id: price],
                                                     converter: CurrencyConverter(rates: []))
        let merged = PositionCalculator.mergedByAsset(PositionCalculator.combined(Array(summaries.values)).positions)

        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged.first?.quantity, 40)
        XCTAssertEqual(merged.first?.costBasis, 7000)       // 10 × 100 + 30 × 200
        XCTAssertEqual(merged.first?.averagePrice, 175)
        XCTAssertEqual(merged.first?.value, 12000)          // 40 × 300
    }

    // Realizovaný zisk a dividendy se sčítají i po letech (Portfolia ukazují letošní rok).
    func testProfitAndDividendsByYear() {
        let summary = calculate([
            buy("2025-03-02", quantity: 10, price: 100),
            sell("2025-06-02", quantity: 2, price: 150),
            sell("2026-02-02", quantity: 1, price: 130),
            transaction(.dividend, date: "2026-04-15", quantity: 1, price: 50, fee: 5, currency: "CZK",
                        assetId: Self.cez.id),
        ])
        XCTAssertEqual(summary.realizedProfitByYear[2025], 100)
        XCTAssertEqual(summary.realizedProfitByYear[2026], 30)
        XCTAssertEqual(summary.dividendsByYear[2026], 45)
        XCTAssertNil(summary.dividendsByYear[2025])
    }

    // MARK: - Koruny

    // Nákup se přepočte kurzem ze dne obchodu, hodnota kurzem ze dne ceny:
    // hodnota v Kč = cena × kusy × kurz ČNB z téhož dne.
    func testValueAndProfitInCzk() {
        let rates = [rate("USD", "2026-11-02", "20"), rate("USD", "2026-11-20", "25")]
        let price = PricePoint(assetId: Self.apple.id, priceDate: day("2026-11-20"), closePrice: 15)
        let summary = calculate([buy("2026-11-02", quantity: 2, price: 10, currency: "USD")],
                                prices: [price], rates: rates)
        let position = summary.positions[0]

        XCTAssertEqual(position.costBasis, 400)            // 2 × 10 × 20
        XCTAssertEqual(position.value, 750)                // 2 × 15 × 25
        XCTAssertEqual(position.unrealizedProfit, 350)
        XCTAssertEqual(position.unrealizedPercent, Decimal(string: "0.875"))
        XCTAssertEqual(summary.value, 750)
        XCTAssertEqual(summary.invested, 400)
    }

    // Dividenda se počítá po srážkové dani, poplatky zvlášť, obojí v korunách.
    func testDividendsAndFeesInCzk() {
        let rates = [rate("USD", "2026-11-13", "23")]
        let summary = calculate([
            transaction(.dividend, date: "2026-11-14", quantity: 1, price: 10, fee: 2, currency: "USD"),
            transaction(.fee, date: "2026-11-14", quantity: 0, price: 0, fee: 38, currency: "CZK", assetId: nil),
        ], rates: rates)

        XCTAssertEqual(summary.dividends, 184)    // (10 − 2) × 23, kurz z pátku 13. 11.
        XCTAssertEqual(summary.fees, 38)
    }

    // Bez kurzu se transakce do výpočtu nedostane a chybějící kurz se nahlásí.
    func testMissingRateIsReported() {
        let summary = calculate([buy("2026-11-02", quantity: 1, price: 10, currency: "USD")])
        XCTAssertTrue(summary.positions.isEmpty)
        XCTAssertEqual(summary.missingRates, [MissingRate(currency: "USD", date: day("2026-11-02"))])
    }

    // Pozice bez ceny je mezi pozicemi, ale v hodnotě účtu není.
    func testPositionWithoutPriceHasNoValue() {
        let summary = calculate([buy("2026-11-02", quantity: 2, price: 100)])
        XCTAssertNil(summary.positions[0].value)
        XCTAssertEqual(summary.value, 0)
        XCTAssertEqual(summary.positionsWithoutPrice.count, 1)
    }

    // MARK: - Pomocné funkce

    // Testovací aktivum (akcie v korunách, aby většina testů nepotřebovala kurzy).
    private static let apple = Asset(id: 1, isin: "US0378331005", symbol: "AAPL", name: "Apple Inc.",
                                     assetType: .stock, currency: "USD", exchange: "US", figi: nil,
                                     createdAt: Date())
    private static let cez = Asset(id: 2, isin: "CZ0005112300", symbol: "CEZ", name: "ČEZ a.s.",
                                   assetType: .stock, currency: "CZK", exchange: "PR", figi: nil,
                                   createdAt: Date())

    private func calculate(_ transactions: [Transaction], prices: [PricePoint] = [],
                           rates: [ExchangeRate] = []) -> PortfolioSummary {
        let assets = [Self.apple.id: Self.apple, Self.cez.id: Self.cez]
        let priceMap = Dictionary(uniqueKeysWithValues: prices.map { ($0.assetId, $0) })
        return PositionCalculator.summary(transactions: transactions, assets: assets, prices: priceMap,
                                          converter: CurrencyConverter(rates: rates))
    }

    // Nákup akcií ČEZ v korunách (nebo Applu, když je zadaná jiná měna).
    private func buy(_ date: String, quantity: Decimal, price: Decimal, fee: Decimal = 0,
                     currency: String = "CZK") -> Transaction {
        transaction(.buy, date: date, quantity: quantity, price: price, fee: fee, currency: currency,
                    assetId: currency == "CZK" ? Self.cez.id : Self.apple.id)
    }

    private func sell(_ date: String, quantity: Decimal, price: Decimal, fee: Decimal = 0) -> Transaction {
        transaction(.sell, date: date, quantity: quantity, price: price, fee: fee, currency: "CZK",
                    assetId: Self.cez.id)
    }

    private var nextId = 0

    private func transaction(_ type: TransactionType, date: String, quantity: Decimal, price: Decimal,
                             fee: Decimal, currency: String, assetId: Int? = 1) -> Transaction {
        nextId += 1
        return Transaction(id: nextId, portfolioId: 1, assetId: assetId, type: type, quantity: quantity,
                           pricePerUnit: price, fee: fee, currency: currency, tradeDate: day(date),
                           externalId: nil, source: .manual, importedAt: nil, note: nil,
                           // Pořadí zapsání podle id, aby transakce ve stejném dni měly pevné pořadí.
                           createdAt: Date(timeIntervalSince1970: TimeInterval(nextId)))
    }

    // Stejná transakce v jiném účtu.
    private func inPortfolio(_ portfolioId: Int, _ transaction: Transaction) -> Transaction {
        Transaction(id: transaction.id, portfolioId: portfolioId, assetId: transaction.assetId,
                    type: transaction.type, quantity: transaction.quantity, pricePerUnit: transaction.pricePerUnit,
                    fee: transaction.fee, currency: transaction.currency, tradeDate: transaction.tradeDate,
                    externalId: nil, source: .manual, importedAt: nil, note: nil, createdAt: transaction.createdAt)
    }

    // Stejná transakce s jiným časem zapsání.
    private func withCreatedAt(_ transaction: Transaction, _ createdAt: Date) -> Transaction {
        Transaction(id: transaction.id, portfolioId: transaction.portfolioId, assetId: transaction.assetId,
                    type: transaction.type, quantity: transaction.quantity, pricePerUnit: transaction.pricePerUnit,
                    fee: transaction.fee, currency: transaction.currency, tradeDate: transaction.tradeDate,
                    externalId: nil, source: .import, importedAt: createdAt, note: nil, createdAt: createdAt)
    }

    private func rate(_ currency: String, _ date: String, _ rate: String, amount: Int = 1) -> ExchangeRate {
        ExchangeRate(currency: currency, rateDate: day(date), rate: Decimal(string: rate) ?? 0, amount: amount)
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
