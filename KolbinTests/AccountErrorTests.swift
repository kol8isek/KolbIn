import XCTest
@testable import Kolbin

// Testy převodu chyb na české hlášky při přihlášení.
final class AccountErrorTests: XCTestCase {

    func testNetworkErrorMeansOffline() {
        XCTAssertEqual(AccountError(URLError(.notConnectedToInternet)), .offline)
        XCTAssertEqual(AccountError(URLError(.timedOut)), .offline)
    }

    func testOtherErrorGetsGeneralCzechMessage() {
        let error = AccountError(CocoaError(.fileNoSuchFile))
        XCTAssertEqual(error, .unknown)
        XCTAssertEqual(error.localizedDescription, "Přihlášení se nepovedlo. Zkuste to prosím znovu.")
    }

    func testEveryErrorHasMessage() {
        let all: [AccountError] = [.wrongCredentials, .emailNotConfirmed, .tooManyAttempts, .offline, .unknown]
        for error in all {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }
}
