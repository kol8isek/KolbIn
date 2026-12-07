import XCTest
@testable import Kolbin

// Testy cenových upozornění (funkce 10): převod řádku z databáze, cena v měně cíle,
// splnění podmínky, kolik do cíle chybí, rychlé volby, kontrola formuláře, text
// notifikace a to, které upozornění se kontrolují.
@MainActor
final class PriceAlertTests: XCTestCase {

    // MARK: - Řádky z databáze

    func testAlertDecodesFromDatabaseRow() throws {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let waiting = try decoder.decode(PriceAlert.self, from: Data("""
        {"id_price_alert": 5, "user_id": "00000000-0000-0000-0000-000000000001", "id_asset": 1,
         "target_price": 5700.1, "currency": "CZK", "direction": "above", "is_active": true,
         "created_at": "2026-12-06T10:15:03Z", "triggered_at": null}
        """.utf8))
        let triggered = try decoder.decode(PriceAlert.self, from: Data("""
        {"id_price_alert": 6, "user_id": "00000000-0000-0000-0000-000000000001", "id_asset": 14,
         "target_price": 90000, "currency": "USD", "direction": "below", "is_active": false,
         "created_at": "2026-12-06T10:15:03Z", "triggered_at": "2026-12-06T11:00:00Z"}
        """.utf8))

        XCTAssertEqual(waiting.targetPrice, Decimal(string: "5700.1"))
        XCTAssertEqual(waiting.direction, .above)
        XCTAssertTrue(waiting.isWaiting)
        XCTAssertFalse(waiting.isTriggered)
        XCTAssertEqual(triggered.direction, .below)
        XCTAssertTrue(triggered.isTriggered)
        XCTAssertFalse(triggered.isWaiting)
    }

    // Při založení se posílají jen sloupce, které vyplňuje uživatel. Splnění zapíše
    // vypnutí a čas splnění.
    func testInputsContainOnlyFilledColumns() throws {
        let input = PriceAlertInput(assetId: 1, targetPrice: Decimal(string: "5700.5") ?? 0, currency: "CZK",
                                    direction: .below)
        let inputJSON = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(input))
                                      as? [String: Any])
        let switchJSON = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(PriceAlertSwitch(isActive: false))) as? [String: Any])
        let triggeredJSON = try XCTUnwrap(JSONSerialization.jsonObject(
            with: JSONEncoder().encode(PriceAlertTriggered(isActive: false, triggeredAt: Date()))) as? [String: Any])

        XCTAssertEqual(Set(inputJSON.keys), ["id_asset", "target_price", "currency", "direction"])
        XCTAssertEqual(inputJSON["direction"] as? String, "below")
        XCTAssertEqual(inputJSON["currency"] as? String, "CZK")
        XCTAssertEqual(Set(switchJSON.keys), ["is_active"])
        XCTAssertEqual(Set(triggeredJSON.keys), ["is_active", "triggered_at"])
        XCTAssertEqual(triggeredJSON["is_active"] as? Bool, false)
    }

    // MARK: - Cena v měně cíle a podmínka

    // Cíl v korunách: cena × kurz ČNB ze dne ceny. Cíl v měně aktiva: cena beze změny.
    func testPriceInTargetCurrency() {
        let latest = PricePoint(assetId: 1, priceDate: day("2026-11-27"), closePrice: Decimal(23840) / 100)
        let converter = CurrencyConverter(rates: [
            ExchangeRate(currency: "USD", rateDate: day("2026-11-27"), rate: Decimal(2312) / 100),
        ])

        XCTAssertEqual(PriceAlertCheck.price(of: latest, assetCurrency: "USD", in: "CZK", converter: converter),
                       Decimal(string: "5511.808"))
        XCTAssertEqual(PriceAlertCheck.price(of: latest, assetCurrency: "USD", in: "USD", converter: converter),
                       Decimal(23840) / 100)
        // Bez kurzu a v jiné měně cena není.
        XCTAssertNil(PriceAlertCheck.price(of: latest, assetCurrency: "USD", in: "CZK",
                                           converter: CurrencyConverter(rates: [])))
        XCTAssertNil(PriceAlertCheck.price(of: latest, assetCurrency: "USD", in: "EUR", converter: converter))
    }

    // Cena přesně na cíli se počítá jako splnění.
    func testConditionIsMetAtTarget() {
        XCTAssertTrue(PriceAlertCheck.isMet(.above, target: 4300, price: 4300))
        XCTAssertTrue(PriceAlertCheck.isMet(.above, target: 4300, price: 4301))
        XCTAssertFalse(PriceAlertCheck.isMet(.above, target: 4300, price: 4299))
        XCTAssertTrue(PriceAlertCheck.isMet(.below, target: 950, price: 950))
        XCTAssertTrue(PriceAlertCheck.isMet(.below, target: 950, price: 949))
        XCTAssertFalse(PriceAlertCheck.isMet(.below, target: 950, price: 997))
    }

    // Hodnoty z Figmy: NVIDIA 4 152 Kč, cíl nad 4 300 Kč → chybí 3,6 %;
    // Apple 5 482 Kč, cíl pod 5 200 Kč → chybí 5,1 %.
    func testRemainingAndProgress() {
        let nvidia = PriceAlertCheck.remaining(.above, target: 4300, price: 4152)
        let apple = PriceAlertCheck.remaining(.below, target: 5200, price: 5482)

        XCTAssertEqual(rounded(nvidia, 3), Decimal(string: "0.036"))
        XCTAssertEqual(rounded(apple, 3), Decimal(string: "0.051"))
        XCTAssertLessThan(PriceAlertCheck.remaining(.above, target: 4300, price: 4400), 0)
        XCTAssertEqual(PriceAlertCheck.progress(target: 4300, price: 4152), 4152.0 / 4300.0, accuracy: 0.000_001)
        XCTAssertEqual(PriceAlertCheck.progress(target: 5200, price: 5482), 5200.0 / 5482.0, accuracy: 0.000_001)
    }

    // MARK: - Rychlé volby

    // Od 100 celé jednotky, od 1 setiny, levnější kryptoměny 6 desetinných míst.
    func testPresetTargetsAreRounded() {
        XCTAssertEqual(PriceAlertCheck.presetTarget(price: 4152, percent: 5, direction: .above), 4360)
        XCTAssertEqual(PriceAlertCheck.presetTarget(price: 4152, percent: 2, direction: .below), 4069)
        XCTAssertEqual(PriceAlertCheck.presetTarget(price: Decimal(2384) / 100, percent: 5, direction: .above),
                       Decimal(string: "25.03"))
        XCTAssertEqual(PriceAlertCheck.presetTarget(price: Decimal(string: "0.1234") ?? 0, percent: 10,
                                                    direction: .above),
                       Decimal(string: "0.13574"))
    }

    // MARK: - Kontrola formuláře

    func testValidation() {
        XCTAssertEqual(PriceAlertCheck.validationError(target: nil, price: 4152, direction: .above),
                       "Zadejte cílovou cenu.")
        XCTAssertEqual(PriceAlertCheck.validationError(target: 0, price: 4152, direction: .above),
                       "Cílová cena musí být větší než nula.")
        XCTAssertEqual(PriceAlertCheck.validationError(target: Decimal(string: "4300.123456789"), price: 4152,
                                                       direction: .above),
                       "Cílová cena může mít nejvýš 8 desetinných míst.")
        XCTAssertEqual(PriceAlertCheck.validationError(target: 4300, price: nil, direction: .above),
                       "Cenu aktiva zatím nemáme, upozornění proto nejde nastavit.")
        // Splněná podmínka by se ohlásila hned.
        XCTAssertEqual(PriceAlertCheck.validationError(target: 4000, price: 4152, direction: .above),
                       "Cílová cena musí být vyšší než aktuální cena.")
        XCTAssertEqual(PriceAlertCheck.validationError(target: 4152, price: 4152, direction: .below),
                       "Cílová cena musí být nižší než aktuální cena.")
        XCTAssertNil(PriceAlertCheck.validationError(target: 4300, price: 4152, direction: .above))
        XCTAssertNil(PriceAlertCheck.validationError(target: 4000, price: 4152, direction: .below))
    }

    // MARK: - Notifikace a formát ceny

    func testNotificationTextAndPriceFormat() {
        let czech = Locale(identifier: "cs_CZ")
        let body = PriceAlertCheck.notificationBody(direction: .above, target: 5700,
                                                    price: Decimal(string: "5711.808") ?? 0,
                                                    currency: "CZK", locale: czech)

        XCTAssertEqual(normalized(body), "Cena vzrostla nad 5 700 Kč. Aktuálně 5 711,81 Kč.")
        XCTAssertEqual(normalized(PriceAlertCheck.priceText(Decimal(23840) / 100, currency: "USD", locale: czech)),
                       "238,40 USD")
        XCTAssertEqual(normalized(PriceAlertCheck.priceText(Decimal(string: "0.1234") ?? 0, currency: "USD",
                                                            locale: czech)),
                       "0,1234 USD")
    }

    // MARK: - Které upozornění se kontrolují

    // Ukázková data: Apple nad 5 700 Kč (čeká), bitcoin pod 90 000 USD (čeká), ETF
    // nad 110 EUR (vypnuté), Apple pod 5 300 Kč (splněné). Ceny se nastaví tak, aby
    // podmínky všech čtyř platily – ohlásit se smí jen ta dvě čekající.
    func testOnlyWaitingAlertsWithPriceAreMet() {
        let assets = Dictionary(uniqueKeysWithValues: SampleData.assets.map { ($0.id, $0) })
        let converter = CurrencyConverter(rates: [
            ExchangeRate(currency: "USD", rateDate: day("2026-12-04"), rate: 25),
        ])
        let prices = WatchlistPrices(latest: [
            1: PricePoint(assetId: 1, priceDate: day("2026-12-04"), closePrice: 230),        // 5 750 Kč
            14: PricePoint(assetId: 14, priceDate: day("2026-12-04"), closePrice: 89_000),
            10: PricePoint(assetId: 10, priceDate: day("2026-12-04"), closePrice: 120),
        ], converter: converter)

        let met = PriceAlertCheck.metAlerts(SampleData.priceAlerts, assets: assets, prices: prices)

        XCTAssertEqual(met.map(\.alert.id), [1, 2])
        XCTAssertEqual(met.map(\.price), [5750, 89_000])
        // Aktivum bez ceny se přeskočí.
        XCTAssertTrue(PriceAlertCheck.metAlerts(SampleData.priceAlerts, assets: assets,
                                                prices: WatchlistPrices()).isEmpty)
    }

    // Karty: nesplněná upozornění (zapnutá nahoře, pak nejnovější), splněná zvlášť.
    // Zvonek jen u čekajícího upozornění.
    func testServiceGroupsAlerts() {
        let service = PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets)

        XCTAssertEqual(service.pendingAlerts.map(\.id), [2, 1, 3])
        XCTAssertEqual(service.triggeredAlerts.map(\.id), [4])
        XCTAssertTrue(service.hasWaitingAlerts)
        XCTAssertTrue(service.hasWaitingAlert(for: 14))
        XCTAssertFalse(service.hasWaitingAlert(for: 10))   // vypnuté
        XCTAssertEqual(service.trackedAssetIds, [1, 10, 14])
        // Před načtením není jasné, která aktiva mají upozornění.
        XCTAssertNil(PriceAlertService().trackedAssetIds)
    }

    // MARK: - Pomocné funkce

    private func day(_ text: String) -> Date {
        DateOnly.date(from: text) ?? Date()
    }

    private func rounded(_ value: Decimal, _ scale: Int) -> Decimal {
        var original = value
        var result = Decimal()
        NSDecimalRound(&result, &original, scale, .plain)
        return result
    }

    // Formátování čísel dává mezi tisíce a před měnu nezlomitelné mezery – pro porovnání
    // se nahradí obyčejnými.
    private func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{00A0}", with: " ").replacingOccurrences(of: "\u{202F}", with: " ")
    }
}
