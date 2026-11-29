import XCTest
@testable import Kolbin

// Testy zámku aplikace: kontrola PINu, počítadlo špatných pokusů, doba zamknutí
// a hláška se správným tvarem slova „pokus“.
// @MainActor: obrazovky a služba běží na hlavním vlákně, testy proto taky.
@MainActor
final class AppLockTests: XCTestCase {

    // MARK: - PIN

    func testCorrectPINIsAccepted() {
        var record = PINRecord(pin: "482913")
        XCTAssertEqual(record.check("482913"), .correct)
    }

    func testWrongPINCountsDownRemainingAttempts() {
        var record = PINRecord(pin: "482913")
        XCTAssertEqual(record.check("000000"), .wrong(remainingAttempts: 4))
        XCTAssertEqual(record.check("111111"), .wrong(remainingAttempts: 3))
    }

    func testFifthWrongPINEndsAttemptsEvenForCorrectPIN() {
        var record = PINRecord(pin: "482913")
        for _ in 1...4 {
            _ = record.check("000000")
        }
        XCTAssertEqual(record.check("000000"), .tooManyAttempts)
        // Po vyčerpání pokusů už nepomůže ani správný PIN.
        XCTAssertEqual(record.check("482913"), .tooManyAttempts)
    }

    func testCorrectPINResetsFailedAttempts() {
        var record = PINRecord(pin: "482913")
        _ = record.check("000000")
        _ = record.check("000000")
        XCTAssertEqual(record.check("482913"), .correct)
        XCTAssertEqual(record.check("000000"), .wrong(remainingAttempts: 4))
    }

    func testSamePINHasDifferentHashThanksToSalt() {
        let first = PINRecord(pin: "123456")
        let second = PINRecord(pin: "123456")
        XCTAssertNotEqual(first.salt, second.salt)
        XCTAssertNotEqual(first.hash, second.hash)
    }

    // Záznam se ukládá do Keychain jako JSON – po načtení musí PIN i počítadlo platit dál.
    func testRecordKeepsWorkingAfterSavingAndLoading() throws {
        var record = PINRecord(pin: "482913")
        _ = record.check("000000")
        let data = try JSONEncoder().encode(record)
        var loaded = try JSONDecoder().decode(PINRecord.self, from: data)
        XCTAssertEqual(loaded.check("111111"), .wrong(remainingAttempts: 3))
        XCTAssertEqual(loaded.check("482913"), .correct)
    }

    // MARK: - Zamknout po

    func testImmediateLockLocksRightAway() {
        let leftAt = Date()
        XCTAssertTrue(AppLockService.LockDelay.immediately.shouldLock(leftAt: leftAt, now: leftAt))
    }

    func testOneMinuteLockWaitsFullMinute() {
        let leftAt = Date()
        let delay = AppLockService.LockDelay.oneMinute
        XCTAssertFalse(delay.shouldLock(leftAt: leftAt, now: leftAt.addingTimeInterval(59)))
        XCTAssertTrue(delay.shouldLock(leftAt: leftAt, now: leftAt.addingTimeInterval(60)))
    }

    // MARK: - Hláška o zbývajících pokusech

    func testWrongPINMessageUsesCzechPlural() {
        XCTAssertEqual(AppLockService.wrongPINMessage(remainingAttempts: 4), "Nesprávný PIN. Zbývají 4 pokusy.")
        XCTAssertEqual(AppLockService.wrongPINMessage(remainingAttempts: 1), "Nesprávný PIN. Zbývá poslední pokus.")
        XCTAssertEqual(AppLockService.wrongPINMessage(remainingAttempts: 5), "Nesprávný PIN. Zbývá 5 pokusů.")
    }
}
