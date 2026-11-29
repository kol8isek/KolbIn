import XCTest
@testable import Kolbin

// Testy pravidel nového hesla (ukazatel síly hesla na obrazovce Registrace).
final class PasswordStrengthTests: XCTestCase {

    func testEmptyPassword() {
        let strength = PasswordStrength(password: "")
        XCTAssertEqual(strength.level, .empty)
        XCTAssertEqual(strength.filledSegments, 0)
        XCTAssertFalse(strength.meetsRequirements)
    }

    func testStrongPasswordMeetsAllRules() {
        let strength = PasswordStrength(password: "Investice24")
        XCTAssertTrue(strength.meetsRequirements)
        XCTAssertEqual(strength.level, .strong)
        // 11 znaků bez zvláštního znaku: bonusový čtvrtý dílek nesvítí (jako ve Figmě).
        XCTAssertEqual(strength.filledSegments, 3)
    }

    func testBonusForLongPasswordOrSymbol() {
        XCTAssertEqual(PasswordStrength(password: "Investice2024").filledSegments, 4)
        XCTAssertEqual(PasswordStrength(password: "Invest!24").filledSegments, 4)
    }

    func testMissingRulesLowerTheLevel() {
        // Jen délka: slabé.
        XCTAssertEqual(PasswordStrength(password: "investice").level, .weak)
        // Délka a číslo, chybí velké písmeno: střední.
        XCTAssertEqual(PasswordStrength(password: "investice24").level, .medium)
        // Krátké heslo s číslem a velkým písmenem: střední, nejde použít.
        let short = PasswordStrength(password: "Inv24")
        XCTAssertEqual(short.level, .medium)
        XCTAssertFalse(short.meetsRequirements)
    }

    func testServerRequiresLowercase() {
        // Velká písmena a číslo bez malých písmen server odmítne, proto ani aplikace heslo nepovolí.
        XCTAssertFalse(PasswordStrength(password: "INVESTICE24").meetsRequirements)
    }
}
