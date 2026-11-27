import Foundation
import Observation
import Supabase

// Služba pro účet: drží stav přihlášení pro celou aplikaci.
//
// @Observable znamená, že SwiftUI sleduje, které vlastnosti si obrazovka přečetla,
// a když se změní (např. state), obrazovku samo překreslí.
// @MainActor znamená, že se stav mění jen na hlavním vlákně, kde se kreslí rozhraní.
//
// Stav služba nehádá: poslouchá události z knihovny Supabase (přihlášení, odhlášení,
// obnovení platnosti), takže se přepne sama, ať se uživatel přihlásí odkudkoli.
@MainActor
@Observable
final class AccountService {
    enum State {
        case checking    // po spuštění se zjišťuje, jestli je někdo přihlášený
        case signedOut   // nikdo není přihlášený
        case signedIn    // uživatel je přihlášený
        case offline     // přihlášení vypršelo a bez internetu ho nejde obnovit
    }

    // private(set): stav čte kdokoli, ale měnit ho smí jen služba sama.
    private(set) var state: State = .checking

    // Poslouchá změny přihlášení po celou dobu běhu aplikace.
    // Volá se jednou z kořenové obrazovky (.task), cyklus nikdy neskončí.
    func start() async {
        // authStateChanges je proud událostí: for await čeká na každou další událost.
        for await (event, session) in supabase.auth.authStateChanges {
            switch event {
            case .initialSession:
                // První událost po spuštění: uložené přihlášení z Keychain, nebo žádné.
                await handleStoredSession(session)
            case .signedIn, .tokenRefreshed, .userUpdated:
                state = .signedIn
            case .signedOut, .userDeleted:
                state = .signedOut
            default:
                break
            }
        }
    }

    // Znovu zkusí obnovit prošlé přihlášení (tlačítko „Zkusit znovu“ na obrazovce bez připojení).
    func retry() async {
        await refreshExpiredSession()
    }

    // Přihlásí uživatele e-mailem a heslem. Když se to povede, knihovna ohlásí událost
    // signedIn a stav se v start() přepne sám. Když ne, vyhodí AccountError s českou hláškou.
    func signIn(email: String, password: String) async throws {
        do {
            try await supabase.auth.signIn(email: email, password: password)
        } catch {
            throw AccountError(error)
        }
    }

    // Odhlásí uživatele. Knihovna nejdřív smaže přihlášení uložené v telefonu a ohlásí
    // odhlášení (stav se tím přepne na signedOut), teprve potom to oznámí serveru.
    // Chyba tedy nastane jen bez internetu a znamená, že se to server nedozví hned –
    // v telefonu je uživatel odhlášený tak jako tak, proto se chyba nezobrazuje.
    func signOut() async {
        try? await supabase.auth.signOut()
    }

    // Rozhodne podle přihlášení uloženého v telefonu.
    private func handleStoredSession(_ session: Session?) async {
        guard let session else {
            state = .signedOut
            return
        }
        if session.isExpired {
            await refreshExpiredSession()
        } else {
            state = .signedIn
        }
    }

    // Krátkodobé přihlášení platí asi hodinu. Když vypršelo, obnoví se na serveru.
    private func refreshExpiredSession() async {
        do {
            // Vrátí platné přihlášení; když vypršelo, knihovna ho na serveru obnoví.
            _ = try await supabase.auth.session
            state = .signedIn
        } catch is URLError {
            // Chyba sítě: telefon není připojený nebo server neodpovídá.
            state = .offline
        } catch {
            // Server přihlášení odmítl (např. smazaný účet), knihovna uživatele odhlásila.
            state = .signedOut
        }
    }
}

// Chyby při práci s účtem, každá se srozumitelnou českou hláškou.
// LocalizedError znamená, že hlášku vrací errorDescription, takže ji obrazovka
// zobrazí přes error.localizedDescription a nemusí znát chyby knihovny Supabase.
enum AccountError: LocalizedError {
    case wrongCredentials   // špatný e-mail nebo heslo
    case emailNotConfirmed  // e-mail ještě nebyl ověřený kódem
    case tooManyAttempts    // server dočasně odmítá další pokusy
    case offline            // chyba sítě
    case unknown            // cokoli jiného

    // Převede chybu z knihovny (nebo ze sítě) na chybu účtu.
    init(_ error: Error) {
        if error is URLError {
            self = .offline
            return
        }
        // „as?“ zkusí chybu převést na typ AuthError; když to nejde, je to jiná chyba.
        guard let authError = error as? AuthError else {
            self = .unknown
            return
        }
        switch authError.errorCode {
        case .invalidCredentials: self = .wrongCredentials
        case .emailNotConfirmed: self = .emailNotConfirmed
        case .overRequestRateLimit: self = .tooManyAttempts
        default: self = .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .wrongCredentials: return "Nesprávný e-mail nebo heslo."
        case .emailNotConfirmed: return "E-mail ještě není ověřený. Ověřte ho kódem, který vám přišel e-mailem."
        case .tooManyAttempts: return "Příliš mnoho pokusů. Zkuste to za chvíli znovu."
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .unknown: return "Přihlášení se nepovedlo. Zkuste to prosím znovu."
        }
    }
}
