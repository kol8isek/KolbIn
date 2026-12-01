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

    private func rate(_ currency: String, _ date: String, _ rate: String, amount: Int = 1) -> ExchangeRate {
        ExchangeRate(currency: currency, rateDate: day(date), rate: Decimal(string: rate) ?? 0, amount: amount)
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
