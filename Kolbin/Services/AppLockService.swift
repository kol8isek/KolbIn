import Foundation
import LocalAuthentication
import Observation

// Služba pro zámek aplikace: PIN, Face ID a zamknutí po odchodu z aplikace.
//
// Zámek platí jen pro tenhle telefon. PIN (jako hash) je v Keychain, volby
// (Face ID, doba Zamknout po) v UserDefaults. Při odhlášení se všechno smaže.
// Kořenová obrazovka podle služby rozhodne, jestli ukáže nastavení PINu,
// obrazovku Odemknutí, nebo záložky.
@MainActor
@Observable
final class AppLockService {
    // Za jak dlouho po odchodu z aplikace se zamkne.
    enum LockDelay: Int, CaseIterable, Identifiable {
        case immediately = 0
        case oneMinute = 60
        case fiveMinutes = 300
        case fifteenMinutes = 900

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .immediately: return "Ihned"
            case .oneMinute: return "1 min"
            case .fiveMinutes: return "5 min"
            case .fifteenMinutes: return "15 min"
            }
        }

        // Jestli se má aplikace zamknout, když byla od `leftAt` do `now` na pozadí.
        func shouldLock(leftAt: Date, now: Date) -> Bool {
            let secondsAway = now.timeIntervalSince(leftAt)
            // Záporná doba = někdo mezitím posunul hodiny telefonu zpátky. Radši zamknout.
            return secondsAway < 0 || secondsAway >= TimeInterval(rawValue)
        }
    }

    // Má uživatel v tomhle telefonu nastavený PIN? Bez něj aplikaci nepustí dál.
    private(set) var isPINSet: Bool
    // Je aplikace právě zamčená (je vidět obrazovka Odemknutí)?
    private(set) var isLocked: Bool
    // Odemyká se i Face ID (nebo Touch ID)?
    private(set) var isBiometricsEnabled: Bool
    // Za jak dlouho po odchodu z aplikace se zamkne.
    var lockDelay: LockDelay {
        didSet { UserDefaults.standard.set(lockDelay.rawValue, forKey: Keys.lockDelay) }
    }

    // Právě probíhá ověření Face ID (je vidět systémové okno).
    private(set) var isAuthenticating = false

    // Je aplikace na obrazovce? Mění se jen při odchodu na pozadí a při návratu (ne když je
    // přes aplikaci systémové okno). Obrazovka Odemknutí podle toho nabídne Face ID.
    private(set) var isAppActive = false

    // Hláška po vynuceném odhlášení (vyčerpané pokusy na PIN). Kořenová obrazovka
    // ji ukáže v okně až na Úvodu, proto ji odhlášení nemaže.
    var signOutNotice: String?

    // Kdy uživatel z aplikace odešel (aplikace přešla na pozadí).
    private var leftAt: Date?

    // Názvy, pod kterými jsou údaje uložené v Keychain a v UserDefaults.
    private enum Keys {
        static let pin = "pin"
        static let biometrics = "lock.biometricsEnabled"
        static let lockDelay = "lock.delaySeconds"
    }

    init() {
        // PIN chybí, jen když v Keychain opravdu není. iOS může aplikaci spustit na pozadí
        // v zamčeném telefonu, kdy Keychain nejde číst – tehdy se bere jako nastavený.
        let isPINSet = !Keychain.isEmpty(Keys.pin)
        self.isPINSet = isPINSet
        // Po spuštění aplikace je s nastaveným PINem vždy zamčeno.
        self.isLocked = isPINSet
        self.isBiometricsEnabled = UserDefaults.standard.bool(forKey: Keys.biometrics)
        let savedDelay = UserDefaults.standard.object(forKey: Keys.lockDelay) as? Int
        self.lockDelay = savedDelay.flatMap(LockDelay.init(rawValue:)) ?? .oneMinute
    }

    // MARK: - PIN

    // Uloží nový PIN (jako hash) a aplikaci odemkne.
    func setPIN(_ pin: String) throws {
        try saveRecord(PINRecord(pin: pin))
        isPINSet = true
        isLocked = false
    }

    // Zkontroluje PIN a započítá pokus. Špatné pokusy se sčítají na obrazovce
    // Odemknutí i při změně PINu, takže hádání nepomůže ani jedna cesta.
    func checkPIN(_ pin: String) -> PINCheckResult {
        guard var record = loadRecord() else {
            // Záznam nejde přečíst (poškozený), PIN tedy není s čím porovnat.
            signOutNotice = "PIN se v telefonu nepodařilo přečíst, proto jsme vás odhlásili. Přihlaste se heslem a nastavte si nový PIN."
            return .tooManyAttempts
        }
        let result = record.check(pin)
        // Počítadlo pokusů se změnilo, proto se záznam uloží znovu.
        try? saveRecord(record)
        if result == .tooManyAttempts {
            signOutNotice = "Pětkrát jste zadali špatný PIN, proto jsme vás z bezpečnostních důvodů odhlásili. Přihlaste se heslem a nastavte si nový PIN."
        }
        return result
    }

    // Zkontroluje PIN z obrazovky Odemknutí. Správný PIN aplikaci odemkne.
    func unlock(with pin: String) -> PINCheckResult {
        let result = checkPIN(pin)
        if result == .correct {
            isLocked = false
        }
        return result
    }

    // Hláška po špatném PINu. Čeština má tři tvary: 1 pokus, 2–4 pokusy, 5 a víc pokusů.
    static func wrongPINMessage(remainingAttempts: Int) -> String {
        switch remainingAttempts {
        case 1:
            return "Nesprávný PIN. Zbývá poslední pokus."
        case 2...4:
            return "Nesprávný PIN. Zbývají \(remainingAttempts) pokusy."
        default:
            return "Nesprávný PIN. Zbývá \(remainingAttempts) pokusů."
        }
    }

    // MARK: - Face ID

    // Biometrie, kterou telefon umí: název pro texty a ikona SF Symbols.
    struct Biometry {
        let name: String   // „Face ID“, „Touch ID“
        let icon: String   // "faceid", "touchid"
    }

    // Biometrie, kterou telefon umí a má nastavenou, nebo nil, když ji nemá
    // (pak se volba Face ID vůbec neukáže a odemyká se jen PINem).
    var biometry: Biometry? {
        let context = LAContext()
        guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else {
            return nil
        }
        switch context.biometryType {
        case .faceID: return Biometry(name: "Face ID", icon: "faceid")
        case .touchID: return Biometry(name: "Touch ID", icon: "touchid")
        case .opticID: return Biometry(name: "Optic ID", icon: "opticid")
        default: return nil
        }
    }

    // Zapne, nebo vypne odemykání Face ID. Při zapnutí se Face ID jednou ověří:
    // iOS se tím zároveň zeptá na povolení a ověří, že u telefonu je majitel.
    func setBiometricsEnabled(_ enabled: Bool) async {
        if enabled {
            isBiometricsEnabled = await authenticateWithBiometrics()
        } else {
            isBiometricsEnabled = false
        }
        UserDefaults.standard.set(isBiometricsEnabled, forKey: Keys.biometrics)
    }

    // Odemkne aplikaci přes Face ID. Když se ověření nepovede (zrušení, cizí obličej),
    // aplikace zůstane zamčená a uživatel zadá PIN.
    func unlockWithBiometrics() async {
        guard isBiometricsEnabled, isLocked else { return }
        if await authenticateWithBiometrics() {
            if var record = loadRecord() {
                record.resetFailedAttempts()
                try? saveRecord(record)
            }
            isLocked = false
        }
    }

    // Ověří majitele přes Face ID před citlivou akcí (smazání účtu). Když Face ID není
    // zapnuté nebo ověření neprojde, vrátí false a obrazovka si řekne o PIN.
    // reason = text v systémovém okně, např. „Potvrzení smazání účtu“.
    func confirmWithBiometrics(reason: String) async -> Bool {
        guard isBiometricsEnabled else { return false }
        return await authenticateWithBiometrics(reason: reason)
    }

    // Ukáže systémové okno Face ID a vrátí, jestli ověření prošlo.
    private func authenticateWithBiometrics(reason: String = "Odemknutí přehledu investic") async -> Bool {
        // Během ověření je aplikace neaktivní (přes ni je systémové okno),
        // kryt v přepínači aplikací se ale ukázat nemá.
        isAuthenticating = true
        defer { isAuthenticating = false }
        // Pro každé ověření nový LAContext – použitý se znovu použít nedá.
        let context = LAContext()
        // Tlačítko v systémovém okně po neúspěšném pokusu: zavře okno a nechá zadat PIN.
        context.localizedFallbackTitle = "Zadat PIN"
        do {
            return try await context.evaluatePolicy(
                .deviceOwnerAuthenticationWithBiometrics,
                localizedReason: reason
            )
        } catch {
            return false
        }
    }

    // MARK: - Odchod z aplikace a návrat

    // Volá kořenová obrazovka, když aplikace přejde na pozadí.
    func appMovedToBackground() {
        leftAt = Date()
        isAppActive = false
    }

    // Volá kořenová obrazovka po návratu do aplikace. Když byla aplikace na pozadí
    // aspoň tak dlouho, jak je nastavené v Zamknout po, zamkne se.
    func appBecameActive() {
        // Při spuštění na pozadí nemusel jít Keychain přečíst (viz init). Teď už to jde,
        // a když v něm PIN není, nastavení PINu se ukáže správně.
        if isPINSet, Keychain.isEmpty(Keys.pin) {
            isPINSet = false
            isLocked = false
        }
        if isPINSet, let leftAt, lockDelay.shouldLock(leftAt: leftAt, now: Date()) {
            isLocked = true
        }
        leftAt = nil
        isAppActive = true
    }

    // MARK: - Odhlášení

    // Smaže PIN i volby. Volá se po odhlášení – další uživatel si nastaví vlastní.
    func reset() {
        isPINSet = false
        isLocked = false
        isBiometricsEnabled = false
        lockDelay = .oneMinute
        leftAt = nil
        Keychain.delete(Keys.pin)
        UserDefaults.standard.removeObject(forKey: Keys.biometrics)
        UserDefaults.standard.removeObject(forKey: Keys.lockDelay)
    }

    // MARK: - Keychain

    private func loadRecord() -> PINRecord? {
        guard let data = Keychain.load(Keys.pin) else { return nil }
        return try? JSONDecoder().decode(PINRecord.self, from: data)
    }

    private func saveRecord(_ record: PINRecord) throws {
        try Keychain.save(try JSONEncoder().encode(record), for: Keys.pin)
    }
}
