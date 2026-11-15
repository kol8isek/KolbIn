import XCTest
@testable import Kolbin

// Testy nastavení projektu. Testy výpočtů (pozice, FIFO, přepočet měn)
// přibudou v dalších krocích jako samostatné soubory.
final class KolbinTests: XCTestCase {

    // Výchozí jazyk aplikace musí být čeština, aby i systémové prvky
    // (například tlačítko „Zrušit“) byly česky.
    func testDevelopmentLanguageIsCzech() {
        XCTAssertEqual(Bundle.main.developmentLocalization, "cs")
    }
}
