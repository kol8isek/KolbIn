import XCTest
@testable import Kolbin

// Testy složení portfolia: podíly podle typu, aktiv, měn a účtů, díl Ostatní,
// největší pozice a datum kurzu ČNB v patičce.
final class PortfolioCompositionTests: XCTestCase {

    // MARK: - Díly a podíly

    // Podíly podle typu aktiva z hodnot pozic ve dvou účtech, od největšího.
    func testSharesByType() {
        let summaries = [1: summary(position(Self.apple, value: 600), position(Self.etf, value: 300)),
                         2: summary(position(Self.bitcoin, value: 100))]
        let slices = PortfolioComposition.slices(by: .type, summaries: summaries, portfolios: Self.portfolios)

        XCTAssertEqual(slices.map(\.title), ["Akcie", "ETF", "Krypto"])
        XCTAssertEqual(slices.map(\.value), [600, 300, 100])
        XCTAssertEqual(slices.map(\.share), [Decimal(6) / 10, Decimal(3) / 10, Decimal(1) / 10])
    }

    // Stejné aktivum ve dvou účtech je ve složení po aktivech jeden díl.
    func testSameAssetInTwoAccountsIsOneSlice() {
        let summaries = [1: summary(position(Self.apple, value: 400)),
                         2: summary(position(Self.apple, value: 200), position(Self.bitcoin, value: 100))]
        let slices = PortfolioComposition.slices(by: .asset, summaries: summaries, portfolios: Self.portfolios)

        XCTAssertEqual(slices.map(\.title), ["Apple Inc.", "Bitcoin"])
        XCTAssertEqual(slices.map(\.value), [600, 100])
    }

    // Víc než čtyři skupiny: tři největší a zbytek v dílu Ostatní, který je poslední.
    // Podíly všech dílů dají dohromady 100 %.
    func testMoreThanFourGroupsEndWithOthers() {
        let slices = PortfolioComposition.slices(by: .asset, summaries: sixAssets, portfolios: Self.portfolios)

        XCTAssertEqual(slices.map(\.title), ["Aktivum 1", "Aktivum 2", "Aktivum 3", "Ostatní"])
        XCTAssertEqual(slices.map(\.value), [80, 50, 30, 40])      // Ostatní = 20 + 15 + 5
        XCTAssertEqual(slices.last?.share, Decimal(2) / 10)
        XCTAssertEqual(slices.reduce(0) { $0 + $1.share }, 1)
    }

    // Přesně čtyři skupiny se do grafu vejdou bez dílu Ostatní.
    func testFourGroupsWithoutOthers() {
        let summaries = [1: summary(position(Self.apple, value: 400), position(Self.etf, value: 300),
                                    position(Self.bitcoin, value: 200), position(Self.fund, value: 100))]
        let slices = PortfolioComposition.slices(by: .type, summaries: summaries, portfolios: Self.portfolios)

        XCTAssertEqual(slices.map(\.title), ["Akcie", "ETF", "Krypto", "Fondy"])
    }

    // Pozice bez hodnoty (chybí cena nebo kurz) a úplně prodané pozice se nepočítají.
    // Bez oceněných pozic je složení prázdné.
    func testPositionsWithoutValueAreSkipped() {
        let summaries = [1: summary(position(Self.apple, value: 300), position(Self.etf, value: nil),
                                    position(Self.bitcoin, value: 0, quantity: 0))]
        let slices = PortfolioComposition.slices(by: .type, summaries: summaries, portfolios: Self.portfolios)

        XCTAssertEqual(slices.map(\.title), ["Akcie"])
        XCTAssertEqual(slices.first?.share, 1)

        let unpriced = [1: summary(position(Self.etf, value: nil))]
        XCTAssertTrue(PortfolioComposition.slices(by: .type, summaries: unpriced, portfolios: Self.portfolios).isEmpty)
    }

    // Měna je měna aktiva, pence (GBX) patří k librám. Účty mají své názvy a účet
    // bez pozic ve složení není.
    func testByCurrencyAndAccount() {
        let summaries = [1: summary(position(Self.apple, value: 500), position(Self.etf, value: 300)),
                         2: summary(position(Self.londonStock, value: 200))]

        let currencies = PortfolioComposition.slices(by: .currency, summaries: summaries, portfolios: Self.portfolios)
        XCTAssertEqual(currencies.map(\.title), ["USD", "EUR", "GBP"])

        let accounts = PortfolioComposition.slices(by: .account, summaries: summaries, portfolios: Self.portfolios)
        XCTAssertEqual(accounts.map(\.title), ["XTB", "Trading 212"])
        XCTAssertEqual(accounts.map(\.value), [800, 200])
    }

    // Největší pozice: pět nejcennějších aktiv, podíl z hodnoty všech účtů.
    func testLargestPositions() {
        let largest = PortfolioComposition.largestPositions(summaries: sixAssets, portfolios: Self.portfolios)

        XCTAssertEqual(largest.map(\.title), ["Aktivum 1", "Aktivum 2", "Aktivum 3", "Aktivum 4", "Aktivum 5"])
        XCTAssertEqual(largest.first?.share, Decimal(4) / 10)      // 80 z 200
        XCTAssertEqual(largest.last?.share, Decimal(75) / 1000)    // 15 z 200
    }

    // MARK: - Kurz ČNB v patičce

    // Datum nejnovějšího kurzu, kterým se přepočítaly hodnoty v cizí měně. Nedělní cena
    // bitcoinu se přepočítá pátečním kurzem. Jen koruny = nic se nepřepočítávalo.
    func testRateDate() {
        let converter = CurrencyConverter(rates: [rate("USD", "2026-12-03"), rate("USD", "2026-12-04"),
                                                  rate("EUR", "2026-12-04")])
        let summaries = [1: summary(position(Self.apple, value: 100, priceDate: "2026-12-03"),
                                    position(Self.bitcoin, value: 100, priceDate: "2026-12-06"))]
        XCTAssertEqual(PortfolioComposition.rateDate(summaries: summaries, converter: converter), day("2026-12-04"))

        let czkOnly = [1: summary(position(Self.cez, value: 100))]
        XCTAssertNil(PortfolioComposition.rateDate(summaries: czkOnly, converter: converter))
    }

    // MARK: - Testovací data

    private static let portfolios = [portfolio(1, "XTB"), portfolio(2, "Trading 212"), portfolio(3, "Coinbase")]

    private static let apple = asset(1, "Apple Inc.", .stock, "USD")
    private static let etf = asset(2, "iShares Core MSCI World", .etf, "EUR")
    private static let bitcoin = asset(3, "Bitcoin", .crypto, "USD")
    private static let fund = asset(4, "Fond Conseq", .fund, "CZK")
    private static let cez = asset(5, "ČEZ a.s.", .stock, "CZK")
    private static let londonStock = asset(6, "Shell plc", .stock, "GBX")

    // Šest aktiv v jednom účtu, dohromady 200 Kč, aby podíly vyšly přesně.
    private var sixAssets: [Int: PortfolioSummary] {
        let values: [Decimal] = [80, 50, 30, 20, 15, 5]
        let positions = values.enumerated().map { index, value in
            position(Self.asset(10 + index, "Aktivum \(index + 1)", .stock, "CZK"), value: value)
        }
        return [1: PortfolioSummary(positions: positions)]
    }

    private func summary(_ positions: Position...) -> PortfolioSummary {
        PortfolioSummary(positions: positions)
    }

    // Pozice s danou hodnotou v Kč a poslední cenou z daného dne.
    private func position(_ asset: Asset, value: Decimal?, quantity: Decimal = 1,
                          priceDate: String = "2026-12-04") -> Position {
        Position(asset: asset, quantity: quantity, costBasis: 0,
                 price: PricePoint(assetId: asset.id, priceDate: day(priceDate), closePrice: 1),
                 value: value, hasOversell: false)
    }

    private static func asset(_ id: Int, _ name: String, _ type: AssetType, _ currency: String) -> Asset {
        Asset(id: id, isin: nil, symbol: "A\(id)", name: name, assetType: type, currency: currency,
              exchange: nil, figi: nil, createdAt: Date())
    }

    private static func portfolio(_ id: Int, _ name: String) -> Portfolio {
        Portfolio(id: id, userId: UUID(), brokerId: nil, name: name, baseCurrency: "CZK",
                  sortOrder: 0, createdAt: Date(), note: nil)
    }

    private func rate(_ currency: String, _ date: String) -> ExchangeRate {
        ExchangeRate(currency: currency, rateDate: day(date), rate: 25)
    }

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }
}
