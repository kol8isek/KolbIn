import XCTest
@testable import Kolbin

// Testy grafu 1D: převod cen během dne ze serveru, graf aktiva v korunách, úsek
// a okamžiky grafu portfolia, hodnota portfolia v každém okamžiku a popisky hodin.
final class IntradayChartTests: XCTestCase {

    // MARK: - Převod ze serveru

    // Tabulka posílá čas bez desetin sekundy, serverová funkce s nimi; oba tvary se
    // převedou na stejný okamžik. Cena 0,1 se nezkreslí.
    func testDecodesBothTimeFormats() throws {
        let json = """
        [{"id_asset": 1, "price_time": "2026-12-04T21:00:00+00:00", "price": 0.1},
         {"id_asset": 1, "price_time": "2026-12-04T21:00:00.000Z", "price": 345.869995}]
        """
        let points = try JSONDecoder().decode([IntradayPoint].self, from: Data(json.utf8))

        XCTAssertEqual(points[0].time, points[1].time)
        XCTAssertEqual(points[0].time, Date(timeIntervalSince1970: 1_796_418_000))
        XCTAssertEqual(points[0].price, Decimal(string: "0.1"))
        XCTAssertEqual(points[1].price, Decimal(string: "345.869995"))
    }

    // MARK: - Graf aktiva

    // Každá cena se přepočítá kurzem ze dne, kdy platila.
    func testAssetPointsUseRateOfThatDay() {
        let converter = CurrencyConverter(rates: [
            ExchangeRate(currency: "USD", rateDate: day("2026-12-03"), rate: 20),
            ExchangeRate(currency: "USD", rateDate: day("2026-12-04"), rate: 25),
        ])
        let prices = [point(1, "2026-12-03T20:00:00Z", 10), point(1, "2026-12-04T15:00:00Z", 10)]

        let points = IntradayChart.points(prices: prices, currency: "USD", converter: converter)

        XCTAssertEqual(points.map(\.value), [200, 250])
        XCTAssertEqual(points.map(\.date), prices.map(\.time))
    }

    // MARK: - Úsek a okamžiky grafu portfolia

    // S kryptoměnou ukáže graf posledních 24 hodin, bez ní od otevření první burzy
    // posledního obchodního dne do poslední ceny.
    func testWindow() {
        let frankfurt = [point(1, "2026-12-04T08:00:00Z", 1), point(1, "2026-12-04T16:30:00Z", 1)]
        let newYork = [point(2, "2026-12-04T14:30:00Z", 1), point(2, "2026-12-04T21:00:00Z", 1)]
        let bitcoin = [point(3, "2026-12-05T11:30:00Z", 1), point(3, "2026-12-06T11:15:00Z", 1)]

        let stocks = IntradayChart.window(for: [1: frankfurt, 2: newYork])
        XCTAssertEqual(stocks?.start, time("2026-12-04T08:00:00Z"))
        XCTAssertEqual(stocks?.end, time("2026-12-04T21:00:00Z"))

        let withCrypto = IntradayChart.window(for: [1: frankfurt, 2: newYork, 3: bitcoin])
        XCTAssertEqual(withCrypto?.start, time("2026-12-05T11:15:00Z"))
        XCTAssertEqual(withCrypto?.end, time("2026-12-06T11:15:00Z"))

        XCTAssertNil(IntradayChart.window(for: [:]))
    }

    // Krok podle délky úseku; okamžiky v celé čtvrthodiny (hodiny) a poslední je konec.
    func testMoments() {
        let session = IntradayChart.moments(from: time("2026-12-04T14:37:00Z"), to: time("2026-12-04T21:00:00Z"))
        XCTAssertEqual(session.stepMinutes, 15)
        XCTAssertEqual(session.dates.first, time("2026-12-04T14:45:00Z"))
        XCTAssertEqual(session.dates.last, time("2026-12-04T21:00:00Z"))
        XCTAssertEqual(session.dates.count, 26)   // 14:45 … 20:45 a konec 21:00

        let fullDay = IntradayChart.moments(from: time("2026-12-05T11:43:00Z"), to: time("2026-12-06T11:43:00Z"))
        XCTAssertEqual(fullDay.stepMinutes, 60)
        XCTAssertEqual(fullDay.dates.first, time("2026-12-05T12:00:00Z"))
        XCTAssertEqual(fullDay.dates.last, time("2026-12-06T11:43:00Z"))
        XCTAssertEqual(fullDay.dates.count, 25)   // 12:00 … 11:00 a konec 11:43
    }

    // MARK: - Hodnota portfolia

    // Dvě akcie v korunách: Frankfurt obchoduje od 8:00, New York od 14:30 (UTC).
    // Před otevřením New Yorku má jeho akcie včerejší zavírací cenu, potom poslední cenu
    // během dne. Poslední bod je celková hodnota s posledními denními cenami.
    func testPortfolioValueDuringDay() throws {
        let result = try XCTUnwrap(IntradayChart.performance(
            transactions: [buy(id: 1, assetId: 1, quantity: 10, price: 100),
                           buy(id: 2, assetId: 2, quantity: 1, price: 1000)],
            assets: assets, latest: latest, history: history, intraday: intraday,
            converter: CurrencyConverter(rates: [])))
        let points = result.performance.points

        XCTAssertEqual(result.step, .minutes(15))
        XCTAssertEqual(points.first?.date, time("2026-12-04T08:00:00Z"))
        XCTAssertEqual(points.last?.date, time("2026-12-04T14:45:00Z"))
        // 8:00: 10 × 110 + včerejší cena 1000.
        XCTAssertEqual(points.first?.value, 2100)
        // 11:00: Frankfurt naposledy 112 (8:30), New York pořád včerejší cena.
        XCTAssertEqual(points.first { $0.date == time("2026-12-04T11:00:00Z") }?.value, 2120)
        // 14:30: New York otevřel za 1010.
        XCTAssertEqual(points.first { $0.date == time("2026-12-04T14:30:00Z") }?.value, 2130)
        // Konec = celková hodnota: 10 × 112 + 1020.
        XCTAssertEqual(points.last?.value, 2140)
        XCTAssertEqual(result.performance.profit, 40)
        XCTAssertEqual(result.performance.percent, Decimal(40) / 2100)
    }

    // Prodané aktivum graf neřídí: jeho starší ceny úsek neprodlouží.
    func testSoldAssetDoesNotChangeWindow() throws {
        let sold = Transaction(id: 3, portfolioId: 1, assetId: 2, type: .sell, quantity: 1, pricePerUnit: 1000,
                               fee: 0, currency: "CZK", tradeDate: day("2026-12-01"), externalId: nil,
                               source: .manual, importedAt: nil, note: nil, createdAt: Date())
        let result = try XCTUnwrap(IntradayChart.performance(
            transactions: [buy(id: 1, assetId: 1, quantity: 10, price: 100),
                           buy(id: 2, assetId: 2, quantity: 1, price: 1000), sold],
            assets: assets, latest: latest, history: history, intraday: intraday,
            converter: CurrencyConverter(rates: [])))

        XCTAssertEqual(result.performance.points.last?.date, time("2026-12-04T08:30:00Z"))
        XCTAssertEqual(result.performance.points.last?.value, 1120)
    }

    // Bez cen během dne graf 1D není.
    func testNoIntradayPrices() {
        XCTAssertNil(IntradayChart.performance(
            transactions: [buy(id: 1, assetId: 1, quantity: 10, price: 100)],
            assets: assets, latest: latest, history: history, intraday: [:],
            converter: CurrencyConverter(rates: [])))
    }

    // MARK: - Popisky

    // Po čtvrthodinách jsou popisky u každé druhé celé hodiny.
    func testHourLabels() {
        let dates = IntradayChart.moments(from: time("2026-12-04T08:00:00Z"), to: time("2026-12-04T14:45:00Z")).dates
        let labels = OverviewHeroCard.labels(for: .minutes(15), dates: dates, locale: Locale(identifier: "cs_CZ"),
                                             timeZone: .gmt)

        XCTAssertEqual(labels.compactMap { $0 }, ["8:00", "10:00", "12:00", "14:00"])
        XCTAssertEqual(labels.first, "8:00")
    }

    // MARK: - Testovací data

    // Akcie z Frankfurtu (1) a z New Yorku (2), obě pro jednoduchost v korunách.
    private let assets: [Int: Asset] = [
        1: Asset(id: 1, isin: "DE0007164600", symbol: "SAP", name: "SAP", assetType: .stock, currency: "CZK",
                 exchange: "XETRA", figi: nil, createdAt: Date()),
        2: Asset(id: 2, isin: "US0378331005", symbol: "AAPL", name: "Apple", assetType: .stock, currency: "CZK",
                 exchange: "US", figi: nil, createdAt: Date()),
    ]

    // Poslední denní ceny (4. 12.) a starší ceny z předchozího dne.
    private var latest: [Int: PricePoint] {
        [1: PricePoint(assetId: 1, priceDate: day("2026-12-04"), closePrice: 112),
         2: PricePoint(assetId: 2, priceDate: day("2026-12-04"), closePrice: 1020)]
    }

    private var history: [Int: [PricePoint]] {
        [1: [PricePoint(assetId: 1, priceDate: day("2026-12-03"), closePrice: 105)],
         2: [PricePoint(assetId: 2, priceDate: day("2026-12-03"), closePrice: 1000)]]
    }

    private var intraday: [Int: [IntradayPoint]] {
        [1: [point(1, "2026-12-04T08:00:00Z", 110), point(1, "2026-12-04T08:15:00Z", 111),
             point(1, "2026-12-04T08:30:00Z", 112)],
         2: [point(2, "2026-12-04T14:30:00Z", 1010), point(2, "2026-12-04T14:45:00Z", 1020)]]
    }

    private func buy(id: Int, assetId: Int, quantity: Decimal, price: Decimal) -> Transaction {
        Transaction(id: id, portfolioId: 1, assetId: assetId, type: .buy, quantity: quantity, pricePerUnit: price,
                    fee: 0, currency: "CZK", tradeDate: day("2026-11-27"), externalId: nil, source: .manual,
                    importedAt: nil, note: nil, createdAt: Date())
    }

    private func point(_ assetId: Int, _ text: String, _ price: Decimal) -> IntradayPoint {
        IntradayPoint(assetId: assetId, time: time(text), price: price)
    }

    private func time(_ text: String) -> Date {
        IntradayPoint.date(from: text) ?? Date()
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
