import XCTest
@testable import Kolbin

// Testy grafu hodnoty na Přehledu: dny sloupců, hodnota v minulosti, zisk za období
// bez vložených peněz, změna za den a výška sloupců z teček.
final class PortfolioHistoryTests: XCTestCase {

    // MARK: - Dny sloupců

    // Rok: konce posledních 11 měsíců a dnešek, jako ve Figmě (Lis … Říj).
    func testYearColumnsAreMonthEnds() {
        let columns = PortfolioHistory.columns(for: .year, firstTrade: day("2020-01-02"), today: day("2026-10-25"))
        XCTAssertEqual(columns.step, .month)
        XCTAssertEqual(columns.dates.count, 12)
        XCTAssertEqual(columns.dates.first, day("2025-11-30"))
        XCTAssertEqual(columns.dates[3], day("2026-02-28"))
        XCTAssertEqual(columns.dates.last, day("2026-10-25"))
    }

    // Měsíc: každý den od dne po začátku období až do dneška.
    func testMonthColumnsAreDays() {
        let columns = PortfolioHistory.columns(for: .month, firstTrade: day("2020-01-02"), today: day("2026-12-05"))
        XCTAssertEqual(columns.step, .day)
        XCTAssertEqual(columns.dates.first, day("2026-11-06"))
        XCTAssertEqual(columns.dates.last, day("2026-12-05"))
        XCTAssertEqual(columns.dates.count, 30)
    }

    // Půl roku: po týdnech zpátky od dneška.
    func testHalfYearColumnsAreWeeks() {
        let columns = PortfolioHistory.columns(for: .halfYear, firstTrade: day("2020-01-02"), today: day("2026-12-05"))
        XCTAssertEqual(columns.step, .week)
        XCTAssertEqual(columns.dates.count, 27)
        XCTAssertEqual(columns.dates.last, day("2026-12-05"))
        XCTAssertEqual(columns.dates[25], day("2026-11-28"))
        XCTAssertGreaterThan(columns.dates[0], day("2026-06-05"))
    }

    // Vše: krok sloupců podle toho, jak dávno byl první obchod.
    func testAllColumnsDependOnFirstTrade() {
        let today = day("2026-12-05")

        let recent = PortfolioHistory.columns(for: .all, firstTrade: day("2026-11-20"), today: today)
        XCTAssertEqual(recent.step, .day)
        XCTAssertEqual(recent.dates.first, day("2026-11-20"))
        XCTAssertEqual(recent.dates.count, 16)

        let monthly = PortfolioHistory.columns(for: .all, firstTrade: day("2025-03-10"), today: today)
        XCTAssertEqual(monthly.step, .month)
        XCTAssertEqual(monthly.dates.first, day("2025-03-31"))
        XCTAssertEqual(monthly.dates.count, 22)

        let quarterly = PortfolioHistory.columns(for: .all, firstTrade: day("2022-02-01"), today: today)
        XCTAssertEqual(quarterly.step, .quarter)
        XCTAssertEqual(quarterly.dates.first, day("2022-03-31"))
        XCTAssertEqual(quarterly.dates.dropLast().last, day("2026-09-30"))
        XCTAssertEqual(quarterly.dates.last, today)

        let yearly = PortfolioHistory.columns(for: .all, firstTrade: day("2018-06-01"), today: today)
        XCTAssertEqual(yearly.step, .year)
        XCTAssertEqual(yearly.dates.first, day("2018-12-31"))
        XCTAssertEqual(yearly.dates.count, 9)
    }

    // MARK: - Zisk za období

    // Příklad z návrhu: na začátku roku 100 000 Kč, během roku nákup za 20 000 Kč
    // a růst o 10 000 Kč. Hodnota je 130 000 Kč, zisk ale jen 10 000 Kč, tedy
    // 10 000 / (100 000 + 20 000) = 8,3 %.
    func testProfitDoesNotCountInvestedMoney() {
        let today = day("2026-12-05")
        let transactions = [
            trade(1, .buy, asset: 1, quantity: 100, price: 1000, on: "2025-01-10"),
            trade(2, .buy, asset: 2, quantity: 20, price: 1000, on: "2026-06-01"),
        ]
        let latest = [1: price(1, "2026-12-04", 1100), 2: price(2, "2026-12-04", 1000)]
        let history = [1: [price(1, "2025-12-04", 1000), price(1, "2026-12-04", 1100)],
                       2: [price(2, "2026-06-01", 1000), price(2, "2026-12-04", 1000)]]

        let start = PortfolioHistory.startDate(for: .year, firstTrade: day("2025-01-10"), today: today)
        let columns = PortfolioHistory.columns(for: .year, firstTrade: day("2025-01-10"), today: today).dates
        let result = PortfolioHistory.performance(start: start, columns: columns, transactions: transactions,
                                                  assets: assets, latest: latest, history: history,
                                                  converter: CurrencyConverter(rates: []))

        XCTAssertEqual(result.points.first?.value, 100_000)   // konec ledna 2026, jen první aktivum
        XCTAssertEqual(result.points.last?.value, 130_000)    // dnes
        XCTAssertEqual(result.profit, 10_000)
        XCTAssertEqual(result.percent, Decimal(10_000) / 120_000)
    }

    // Peníze z prodeje a dividenda patří do zisku, i když hodnota po prodeji klesne na nulu:
    // na začátku 10 ks po 100 Kč, prodej za 120 Kč a dividenda 50 Kč → zisk 250 Kč.
    func testSaleAndDividendCountAsProfit() {
        let transactions = [
            trade(1, .buy, asset: 1, quantity: 10, price: 100, on: "2026-01-05"),
            trade(2, .sell, asset: 1, quantity: 10, price: 120, on: "2026-11-02"),
            trade(3, .dividend, asset: 1, quantity: 1, price: 50, on: "2026-11-03"),
        ]
        let latest = [1: price(1, "2026-12-04", 130)]
        let history = [1: [price(1, "2026-11-04", 100), price(1, "2026-12-04", 130)]]

        let result = PortfolioHistory.performance(start: day("2026-11-01"), columns: [day("2026-12-05")],
                                                  transactions: transactions, assets: assets, latest: latest,
                                                  history: history, converter: CurrencyConverter(rates: []))
        XCTAssertEqual(result.points.last?.value, 0)
        XCTAssertEqual(result.profit, 250)
        XCTAssertEqual(result.percent, Decimal(250) / 1000)
    }

    // Vše začíná dnem před prvním obchodem, kdy je hodnota nula: zisk je celý zisk od nákupu.
    func testAllTimeProfitStartsFromZero() {
        let transactions = [trade(1, .buy, asset: 1, quantity: 10, price: 100, on: "2026-11-20")]
        let latest = [1: price(1, "2026-12-04", 130)]
        let today = day("2026-12-05")

        let start = PortfolioHistory.startDate(for: .all, firstTrade: day("2026-11-20"), today: today)
        let columns = PortfolioHistory.columns(for: .all, firstTrade: day("2026-11-20"), today: today).dates
        let result = PortfolioHistory.performance(start: start, columns: columns, transactions: transactions,
                                                  assets: assets, latest: latest, history: [:],
                                                  converter: CurrencyConverter(rates: []))
        XCTAssertEqual(start, day("2026-11-19"))
        XCTAssertEqual(result.profit, 300)
        XCTAssertEqual(result.percent, Decimal(300) / 1000)
    }

    // MARK: - Ceny v minulosti

    // Bez ceny v historii se vezme cena z posledního nákupu; aktivum bez poslední ceny
    // se neoceňuje vůbec (nebylo by ani v dnešní hodnotě).
    func testPricesOnDateFallBackToTradePrice() {
        let transactions = [
            trade(1, .buy, asset: 1, quantity: 1, price: 95, on: "2026-11-10"),
            trade(2, .buy, asset: 2, quantity: 1, price: 50, on: "2026-11-10"),
        ]
        let latest = [1: price(1, "2026-12-04", 110)]
        let history = [1: [price(1, "2026-11-20", 100), price(1, "2026-12-04", 110)]]

        let early = PortfolioHistory.prices(on: day("2026-11-15"), latest: latest, history: history,
                                            transactions: transactions, assets: assets)
        XCTAssertEqual(early[1]?.closePrice, 95)
        XCTAssertNil(early[2])

        let later = PortfolioHistory.prices(on: day("2026-11-25"), latest: latest, history: history,
                                            transactions: transactions, assets: assets)
        XCTAssertEqual(later[1]?.closePrice, 100)

        let today = PortfolioHistory.prices(on: day("2026-12-05"), latest: latest, history: history,
                                            transactions: transactions, assets: assets)
        XCTAssertEqual(today[1]?.closePrice, 110)
    }

    // MARK: - Změna za den

    func testDailyChangeComparesWithPreviousPrice() {
        let history = [price(1, "2026-12-02", 90), price(1, "2026-12-03", 100), price(1, "2026-12-04", 110)]
        XCTAssertEqual(PortfolioHistory.dailyChange(latest: price(1, "2026-12-04", 110), history: history),
                       Decimal(1) / 10)
        XCTAssertNil(PortfolioHistory.dailyChange(latest: price(1, "2026-12-02", 90), history: history))
    }

    // MARK: - Graf z teček

    // Nejnižší hodnota má dvě čárky, nejvyšší deset; nula (před nákupem) žádnou
    // a stejné hodnoty jsou do poloviny.
    func testDotLevels() {
        XCTAssertEqual(ValueDotChart.levels(for: [0, 100, 150, 200]), [0, 2, 6, 10])
        XCTAssertEqual(ValueDotChart.levels(for: [50, 50]), [5, 5])
        XCTAssertEqual(ValueDotChart.levels(for: [0, 0]), [0, 0])
    }

    // Při velkém písmu zůstane každý druhý popisek, dnešní (poslední) vždy.
    func testEverySecondLabelKeepsToday() {
        XCTAssertEqual(ValueDotChart.everySecond(["Led", nil, "Bře", "Dub", "Kvě"]),
                       [nil, nil, "Bře", nil, "Kvě"])
    }

    // MARK: - Pomocné funkce

    // Dvě aktiva v korunách, aby nebyly potřeba kurzy.
    private let assets: [Int: Asset] = [
        1: Asset(id: 1, isin: "CZ0005112300", symbol: "CEZ", name: "ČEZ", assetType: .stock,
                 currency: "CZK", exchange: "PR", figi: nil, createdAt: Date()),
        2: Asset(id: 2, isin: "CZ0008019106", symbol: "KOMB", name: "Komerční banka", assetType: .stock,
                 currency: "CZK", exchange: "PR", figi: nil, createdAt: Date()),
    ]

    private func trade(_ id: Int, _ type: TransactionType, asset: Int, quantity: Decimal, price: Decimal,
                       on date: String) -> Transaction {
        Transaction(id: id, portfolioId: 1, assetId: asset, type: type, quantity: quantity, pricePerUnit: price,
                    fee: 0, currency: "CZK", tradeDate: day(date), externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: Date())
    }

    private func price(_ assetId: Int, _ date: String, _ value: Decimal) -> PricePoint {
        PricePoint(assetId: assetId, priceDate: day(date), closePrice: value)
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
