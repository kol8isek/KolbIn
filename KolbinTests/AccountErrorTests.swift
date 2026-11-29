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
        XCTAssertEqual(error.localizedDescription, "Něco se nepovedlo. Zkuste to prosím znovu.")
    }

    func testEveryErrorHasMessage() {
        let all: [AccountError] = [.wrongCredentials, .emailNotConfirmed, .emailAlreadyRegistered,
                                   .weakPassword, .samePassword, .invalidCode, .linkExpired,
                                   .emailNotAllowed, .tooManyEmails, .tooManyAttempts, .accountNotDeleted,
                                   .offline, .unknown]
        for error in all {
            XCTAssertFalse(error.localizedDescription.isEmpty)
        }
    }
}
