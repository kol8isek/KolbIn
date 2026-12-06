import XCTest
@testable import Kolbin

// Testy Detailu aktiva: začátek období, graf ceny v korunách, vybraný den, změna
// za den a součet pozic jednoho aktiva ve více účtech.
final class AssetChartTests: XCTestCase {

    // MARK: - Období

    // Vše začíná u historie na serveru (2020), ostatní období stejně jako na Přehledu.
    func testStartDates() {
        let today = day("2026-12-05")
        XCTAssertEqual(AssetChart.startDate(for: .all, today: today), day("2020-01-01"))
        XCTAssertEqual(AssetChart.startDate(for: .month, today: today), day("2026-11-05"))
        XCTAssertEqual(AssetChart.startDate(for: .year, today: today), day("2025-12-05"))
    }

    // MARK: - Graf v korunách

    // Každý den se přepočítá kurzem z toho dne; o víkendu platí páteční kurz
    // a den před prvním kurzem se vynechá.
    func testPointsUseRateOfThatDay() {
        let converter = CurrencyConverter(rates: [
            ExchangeRate(currency: "USD", rateDate: day("2026-12-04"), rate: 20),        // pátek
            ExchangeRate(currency: "USD", rateDate: day("2026-12-07"), rate: 25),        // pondělí
        ])
        let prices = [price("2026-12-03", 10), price("2026-12-04", 10),
                      price("2026-12-06", 10), price("2026-12-07", 10)]

        let points = AssetChart.points(prices: prices, currency: "USD", converter: converter)

        XCTAssertEqual(points.map(\.date), [day("2026-12-04"), day("2026-12-06"), day("2026-12-07")])
        XCTAssertEqual(points.map(\.value), [200, 200, 250])
    }

    // Aktivum v korunách se nepřepočítává.
    func testCzkPricesStayTheSame() {
        let points = AssetChart.points(prices: [price("2026-12-04", Decimal(string: "1234.5") ?? 0)],
                                       currency: "CZK", converter: CurrencyConverter(rates: []))
        XCTAssertEqual(points.first?.value, Decimal(string: "1234.5"))
    }

    // Prst mezi dvěma dny vybere bližší den.
    func testNearestPoint() {
        let points = [ValuePoint(date: day("2026-12-03"), value: 1), ValuePoint(date: day("2026-12-04"), value: 2)]
        let evening = day("2026-12-03").addingTimeInterval(20 * 60 * 60)
        XCTAssertEqual(AssetChart.nearest(to: evening, in: points)?.value, 2)
        XCTAssertNil(AssetChart.nearest(to: evening, in: []))
    }

    // MARK: - Změna za den

    // Cena z 200 na 205 USD při kurzu 23: +115 Kč a +2,5 %.
    func testDailyChangeInCrowns() {
        let converter = CurrencyConverter(rates: [ExchangeRate(currency: "USD", rateDate: day("2026-12-04"), rate: 23)])
        let history = [price("2026-12-03", 200), price("2026-12-04", 205)]

        let change = AssetChart.dailyChange(latest: price("2026-12-04", 205), history: history,
                                            currency: "USD", converter: converter)

        XCTAssertEqual(change?.amount, 115)
        XCTAssertEqual(change?.percent, Decimal(5) / 200)
        // Bez předchozí ceny změna není.
        XCTAssertNil(AssetChart.dailyChange(latest: price("2026-12-03", 200), history: history,
                                            currency: "USD", converter: converter))
    }

    // MARK: - Moje pozice

    // 12 ks za 48 600 Kč a 8 ks za 35 600 Kč: 20 ks, průměr 4 210 Kč, hodnoty se sečtou.
    func testTotalPositionAveragesAllAccounts() {
        let positions = [position(quantity: 12, cost: 48_600, value: 65_784),
                         position(quantity: 8, cost: 35_600, value: 43_862)]

        let total = PositionCalculator.total(of: positions)

        XCTAssertEqual(total?.quantity, 20)
        XCTAssertEqual(total?.averagePrice, 4_210)
        XCTAssertEqual(total?.value, 109_646)
        XCTAssertEqual(total?.unrealizedProfit, 25_446)
        XCTAssertNil(PositionCalculator.total(of: []))
    }

    // Když u jednoho účtu hodnota chybí (chybí kurz), celková hodnota se neukáže.
    func testTotalValueNeedsAllValues() {
        let total = PositionCalculator.total(of: [position(quantity: 1, cost: 100, value: 120),
                                                  position(quantity: 1, cost: 100, value: nil)])
        XCTAssertNil(total?.value)
        XCTAssertEqual(total?.quantity, 2)
    }

    // MARK: - Pomocné funkce

    private let asset = Asset(id: 1, isin: "US0378331005", symbol: "AAPL", name: "Apple Inc.", assetType: .stock,
                              currency: "USD", exchange: "US", figi: nil, createdAt: Date())

    private func position(quantity: Decimal, cost: Decimal, value: Decimal?) -> Position {
        Position(asset: asset, quantity: quantity, costBasis: cost, price: nil, value: value, hasOversell: false)
    }

    private func price(_ date: String, _ value: Decimal) -> PricePoint {
        PricePoint(assetId: 1, priceDate: day(date), closePrice: value)
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
