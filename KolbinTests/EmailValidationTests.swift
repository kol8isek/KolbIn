import XCTest
@testable import Kolbin

// Testy kontroly tvaru e-mailu (zelená fajfka v poli E-mail na obrazovce Přihlášení).
final class EmailValidationTests: XCTestCase {

    func testValidEmails() {
        XCTAssertTrue("jan.novak@email.cz".isValidEmail)
        XCTAssertTrue("a@b.co".isValidEmail)
        // Mezery na začátku a na konci se ignorují (často zůstanou po vložení ze schránky).
        XCTAssertTrue(" jan@email.cz ".isValidEmail)
    }

    func testInvalidEmails() {
        let invalid = ["", "jan", "jan@", "@email.cz", "jan@email", "jan@email.",
                       "jan novak@email.cz", "jan@@email.cz"]
        for email in invalid {
            XCTAssertFalse(email.isValidEmail, "„\(email)“ nemá být platný e-mail")
        }
    }
}
