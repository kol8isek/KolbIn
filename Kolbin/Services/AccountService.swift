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
