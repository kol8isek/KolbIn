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
        case checking            // po spuštění se zjišťuje, jestli je někdo přihlášený
        case signedOut           // nikdo není přihlášený
        case signedIn            // uživatel je přihlášený
        case offline             // přihlášení vypršelo a teď ho nejde obnovit (internet, porucha serveru)
        case settingNewPassword  // uživatel přišel z odkazu pro obnovu hesla a zadává nové
    }

    // private(set): stav čte kdokoli, ale měnit ho smí jen služba sama.
    private(set) var state: State = .checking

    // Chyba z odkazu v e-mailu (např. odkaz vypršel). Kořenová obrazovka ji ukáže v okně.
    var linkErrorMessage: String?

    // Účet byl právě smazaný. Kořenová obrazovka to potvrdí oknem na Úvodu.
    var isShowingAccountDeleted = false

    // Přihlášení ukončil server, ne uživatel (např. změna hesla na jiném zařízení).
    // Kořenová obrazovka to vysvětlí oknem na Úvodu.
    var isShowingSessionEnded = false

    // Id přihlášeného uživatele, nil = nikdo. Kořenová obrazovka podle něj pozná, že se
    // v telefonu přihlásil jiný účet (odkaz pro obnovu hesla z cizího e-mailu).
    private(set) var userId: UUID?

    // Odhlašuje se uživatel sám? Odhlášení, které sám nevyvolal, se mu vysvětlí.
    private var isSigningOut = false

    // Zda uživatel právě obnovuje heslo. Odkaz z e-mailu uživatele přihlásí
    // (knihovna ohlásí signedIn), ale místo záložek má nejdřív zadat nové heslo.
    // Pamatuje se i v UserDefaults: když se aplikace mezitím zavře, po spuštění se
    // obrazovka pro nové heslo ukáže znovu.
    private var isResettingPassword = UserDefaults.standard.bool(forKey: "account.resettingPassword") {
        didSet { UserDefaults.standard.set(isResettingPassword, forKey: "account.resettingPassword") }
    }

    // Poslouchá změny přihlášení po celou dobu běhu aplikace.
    // Volá se jednou z kořenové obrazovky (.task), cyklus nikdy neskončí.
    func start() async {
        // authStateChanges je proud událostí: for await čeká na každou další událost.
        for await (event, session) in supabase.auth.authStateChanges {
            userId = session?.user.id
            switch event {
            case .initialSession:
                // První událost po spuštění: uložené přihlášení z Keychain, nebo žádné.
                await handleStoredSession(session)
            case .signedIn, .tokenRefreshed, .userUpdated:
                state = isResettingPassword ? .settingNewPassword : .signedIn
            case .passwordRecovery:
                state = .settingNewPassword
            case .signedOut, .userDeleted:
                handleSignedOut()
            default:
                break
            }
        }
    }

    // Uživatel je odhlášený. Když se neodhlásil sám, přihlášení zrušil server: třeba po změně
    // hesla nebo smazání účtu na jiném zařízení. Bez vysvětlení by se jen objevil Úvod.
    private func handleSignedOut() {
        if !isSigningOut && state != .signedOut {
            isShowingSessionEnded = true
        }
        isSigningOut = false
        isResettingPassword = false
        state = .signedOut
    }

    // Znovu zkusí obnovit prošlé přihlášení (tlačítko „Zkusit znovu“ na obrazovce bez připojení).
    func retry() async {
        await refreshExpiredSession()
    }

    // MARK: - Přihlášení a registrace

    // Přihlásí uživatele e-mailem a heslem. Když se to povede, knihovna ohlásí událost
    // signedIn a stav se v start() přepne sám. Když ne, vyhodí AccountError s českou hláškou.
    func signIn(email: String, password: String) async throws {
        do {
            try await supabase.auth.signIn(email: email, password: password)
        } catch {
            throw AccountError(error)
        }
    }

    // Založí nový účet. Server pošle na e-mail šestimístný kód, kterým se účet ověří
    // (verifySignUp). Do té doby uživatel přihlášený není.
    func signUp(email: String, password: String) async throws {
        let response: AuthResponse
        do {
            response = try await supabase.auth.signUp(email: email, password: password)
        } catch {
            throw AccountError(error)
        }
        // Když účet s tímto e-mailem už existuje a je ověřený, server z bezpečnostních
        // důvodů chybu nevrátí – pošle jen uživatele bez přihlašovacích metod (identities).
        // Kód by v tom případě nepřišel, proto to aplikace pozná a řekne to uživateli.
        if response.user.identities?.isEmpty == true {
            throw AccountError.emailAlreadyRegistered
        }
    }

    // Ověří e-mail šestimístným kódem. Když kód sedí, server uživatele rovnou přihlásí
    // (knihovna ohlásí signedIn a aplikace se přepne na záložky).
    func verifySignUp(email: String, code: String) async throws {
        do {
            try await supabase.auth.verifyOTP(email: email, token: code, type: .signup)
        } catch {
            throw AccountError(error)
        }
    }

    // Pošle ověřovací kód znovu (tlačítko „Poslat znovu“).
    func resendSignUpCode(email: String) async throws {
        do {
            try await supabase.auth.resend(email: email, type: .signup)
        } catch {
            throw AccountError(error)
        }
    }

    // MARK: - Obnova hesla

    // Pošle e-mail s odkazem pro nastavení nového hesla. Server odpoví stejně, i když
    // účet s tímto e-mailem neexistuje – nikdo tak nezjistí, kdo má v aplikaci účet.
    func sendPasswordReset(email: String) async throws {
        do {
            try await supabase.auth.resetPasswordForEmail(email, redirectTo: SupabaseConfig.passwordResetURL)
        } catch {
            throw AccountError(error)
        }
    }

    // Zpracuje adresu, kterou iOS otevřelo v aplikaci (odkaz pro obnovu hesla z e-mailu).
    // Z adresy se získá přihlášení a aplikace ukáže obrazovku pro nové heslo.
    func handleOpenURL(_ url: URL) async {
        guard url.host == SupabaseConfig.passwordResetURL.host else { return }
        isResettingPassword = true
        do {
            try await supabase.auth.session(from: url)
            state = .settingNewPassword
        } catch {
            isResettingPassword = false
            // Bez internetu se odkaz nedá ověřit, ale pořád může platit.
            let isOffline = AccountError(error) == .offline
            linkErrorMessage = (isOffline ? AccountError.offline : .linkExpired).localizedDescription
        }
    }

    // Uloží nové heslo. Potom už je uživatel normálně přihlášený a vidí záložky.
    func setNewPassword(_ password: String) async throws {
        do {
            try await supabase.auth.update(user: UserAttributes(password: password))
        } catch {
            throw AccountError(error)
        }
        isResettingPassword = false
        state = .signedIn
    }

    // MARK: - Odhlášení

    // Odhlásí uživatele jen v tomhle telefonu (scope: .local). Bez toho by knihovna
    // ukončila přihlášení na všech zařízeních a ostatní by do hodiny přišla i o PIN.
    // Knihovna nejdřív smaže přihlášení uložené v telefonu a ohlásí odhlášení (stav se tím
    // přepne na signedOut), teprve potom to oznámí serveru. Chyba tedy nastane jen bez
    // internetu a znamená, že se to server nedozví hned – v telefonu je uživatel odhlášený
    // tak jako tak, proto se chyba nezobrazuje.
    func signOut() async {
        // Odhlášení vyvolal uživatel (nebo aplikace po pěti špatných PINech), okno
        // „Přihlášení skončilo“ se proto neukáže. Bez přihlášení knihovna nic neohlásí.
        if supabase.auth.currentSession != nil {
            isSigningOut = true
        }
        try? await supabase.auth.signOut(scope: .local)
    }

    // MARK: - Smazání účtu

    // Smaže účet i se všemi daty. Aplikace to sama neumí (veřejný klíč to nedovolí),
    // proto zavolá serverovou funkci delete-account, která účet smaže tajným klíčem.
    // Knihovna k volání sama přidá přihlašovací token, podle něj funkce pozná, čí účet smazat.
    func deleteAccount() async throws {
        do {
            try await supabase.functions.invoke("delete-account")
        } catch is URLError {
            throw AccountError.offline
        } catch {
            throw AccountError.accountNotDeleted
        }
        // Účet na serveru už není. Odhlášení smaže přihlášení uložené v telefonu
        // a kořenová obrazovka po něm smaže i PIN a volby zámku.
        isShowingAccountDeleted = true
        await signOut()
    }

    // MARK: - Uložené přihlášení

    // Rozhodne podle přihlášení uloženého v telefonu.
    private func handleStoredSession(_ session: Session?) async {
        guard let session else {
            state = .signedOut
            return
        }
        if session.isExpired {
            await refreshExpiredSession()
        } else {
            state = isResettingPassword ? .settingNewPassword : .signedIn
        }
    }

    // Krátkodobé přihlášení platí asi hodinu. Když vypršelo, obnoví se na serveru.
    private func refreshExpiredSession() async {
        do {
            // Vrátí platné přihlášení; když vypršelo, knihovna ho na serveru obnoví.
            _ = try await supabase.auth.session
            state = isResettingPassword ? .settingNewPassword : .signedIn
        } catch {
            // Když server přihlášení opravdu odmítl (např. smazaný účet), knihovna ho v telefonu
            // smazala a uživatel je odhlášený. Jinak není připojení nebo má server poruchu:
            // přihlášení v telefonu zůstává a stačí to zkusit později. Nesmí se to brát jako
            // odhlášení, protože při něm se maže i PIN.
            if supabase.auth.currentSession == nil {
                handleSignedOut()
            } else {
                state = .offline
            }
        }
    }
}

// Chyby při práci s účtem, každá se srozumitelnou českou hláškou.
// LocalizedError znamená, že hlášku vrací errorDescription, takže ji obrazovka
// zobrazí přes error.localizedDescription a nemusí znát chyby knihovny Supabase.
enum AccountError: LocalizedError {
    case wrongCredentials        // špatný e-mail nebo heslo
    case emailNotConfirmed       // e-mail ještě nebyl ověřený kódem
    case emailAlreadyRegistered  // účet s tímto e-mailem už existuje
    case weakPassword            // heslo nesplňuje pravidla serveru
    case samePassword            // nové heslo je stejné jako staré
    case invalidCode             // ověřovací kód je špatný nebo vypršel
    case linkExpired             // odkaz z e-mailu už neplatí
    case emailNotAllowed         // na tuto adresu server teď nesmí poslat e-mail
    case tooManyEmails           // e-mailů bylo odesláno moc, je potřeba počkat
    case tooManyAttempts         // server dočasně odmítá další pokusy
    case accountNotDeleted       // serverová funkce účet nesmazala
    case offline                 // chyba sítě
    case unknown                 // cokoli jiného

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
        case .emailExists, .userAlreadyExists: self = .emailAlreadyRegistered
        case .weakPassword: self = .weakPassword
        case .samePassword: self = .samePassword
        case .otpExpired: self = .invalidCode
        case .flowStateNotFound, .flowStateExpired, .badCodeVerifier: self = .linkExpired
        case .emailAddressNotAuthorized: self = .emailNotAllowed
        case .overEmailSendRateLimit: self = .tooManyEmails
        case .overRequestRateLimit: self = .tooManyAttempts
        default: self = .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .wrongCredentials: return "Nesprávný e-mail nebo heslo."
        case .emailNotConfirmed: return "E-mail ještě není ověřený. Ověřte ho kódem, který vám přišel e-mailem."
        case .emailAlreadyRegistered: return "Účet s tímto e-mailem už existuje. Přihlaste se."
        case .weakPassword: return "Heslo je příliš slabé. Použijte aspoň 8 znaků, číslo, velké a malé písmeno."
        case .samePassword: return "Nové heslo musí být jiné než to dosavadní."
        case .invalidCode: return "Kód není správný nebo už vypršel. Zkontrolujte ho, nebo si nechte poslat nový."
        case .linkExpired: return "Odkaz už neplatí. Požádejte o nový a otevřete ho v tomto iPhonu."
        case .emailNotAllowed: return "Na tuto adresu teď nejde poslat e-mail."
        case .tooManyEmails: return "E-mailů jsme poslali příliš mnoho. Zkuste to prosím později."
        case .tooManyAttempts: return "Příliš mnoho pokusů. Zkuste to za chvíli znovu."
        case .accountNotDeleted: return "Účet se nepodařilo smazat. Zkuste to prosím za chvíli znovu."
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .unknown: return "Něco se nepovedlo. Zkuste to prosím znovu."
        }
    }
}
