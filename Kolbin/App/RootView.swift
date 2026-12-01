import SwiftUI

// Kořenová obrazovka: podle stavu přihlášení ukáže, co má uživatel vidět.
// Když služba pro účet změní stav, SwiftUI tuto obrazovku samo překreslí.
struct RootView: View {
    // Služby pro účet a zámek aplikace, které do prostředí vložil MainApp.
    @Environment(AccountService.self) private var account
    @Environment(AppLockService.self) private var lock
    // Fáze aplikace: active = na obrazovce, inactive = přepínač aplikací nebo
    // systémové okno, background = na pozadí.
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch account.state {
            case .checking:
                LaunchView()
            case .signedOut:
                WelcomeView()
            case .offline:
                OfflineView()
            case .signedIn:
                signedInContent
            case .settingNewPassword:
                NewPasswordView()
            }
        }
        // Kryt v přepínači aplikací: když uživatel z aplikace odchází, obsah se
        // překryje logem, aby v náhledu nebyla vidět čísla z portfolia.
        .overlay {
            if isShowingPrivacyCover {
                PrivacyCover()
            }
        }
        // Přechod mezi obrazovkami se krátce prolne.
        .animation(.easeInOut(duration: 0.25), value: account.state)
        .animation(.easeInOut(duration: 0.25), value: lock.isPINSet)
        // Odchod z aplikace a návrat: služba zámku podle toho aplikaci zamkne.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                lock.appMovedToBackground()
            case .active:
                lock.appBecameActive()
            default:
                break
            }
        }
        // Po odhlášení (i vynuceném) se smaže PIN, volby zámku a kopie tržních dat
        // v telefonu – další uživatel začíná načisto.
        .onChange(of: account.state) { _, state in
            if state == .signedOut {
                lock.reset()
                MarketDataCache.shared.deleteAll()
            }
        }
        // Vysvětlení po vynuceném odhlášení (pětkrát špatný PIN).
        .alert("Odhlásili jsme vás", isPresented: isShowingSignOutNotice) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(lock.signOutNotice ?? "")
        }
        // Potvrzení po smazání účtu (ukáže se už na Úvodu).
        // Bindable(account) dovolí oknu zapisovat do vlastnosti služby: zavřením se vynuluje.
        .alert("Účet je smazaný", isPresented: Bindable(account).isShowingAccountDeleted) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Váš účet i všechna jeho data jsme smazali.")
        }
        // .task spustí poslouchání změn přihlášení, jakmile se obrazovka objeví.
        .task {
            await account.start()
        }
        // iOS otevřelo v aplikaci adresu io.github.kol8isek.portfolio://… (odkaz z e-mailu).
        .onOpenURL { url in
            Task { await account.handleOpenURL(url) }
        }
        // Když odkaz z e-mailu nejde použít (vypršel), ukáže se okno s vysvětlením.
        .alert("Odkaz nejde použít", isPresented: isShowingLinkError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(account.linkErrorMessage ?? "")
        }
    }

    // Přihlášený uživatel: bez PINu nejdřív nastavení zámku (je povinný), s PINem záložky.
    // Zamčená aplikace má přes záložky obrazovku Odemknutí. Záložky pod ní zůstávají,
    // takže po odemknutí je uživatel tam, kde skončil.
    @ViewBuilder private var signedInContent: some View {
        if lock.isPINSet {
            MainTabView()
                .overlay {
                    // Bez animace: obrazovka Odemknutí přepíná tmavý režim, a při
                    // prolínání by záložky na okamžik probleskly v tmavých barvách.
                    if lock.isLocked {
                        UnlockView()
                    }
                }
        } else {
            NavigationStack {
                SecuritySetupView(isOnboarding: true)
            }
        }
    }

    // Kryt se ukáže jen u odemčené aplikace s PINem, když není na obrazovce.
    // Ne během ověření Face ID – to je přes aplikaci jen systémové okno.
    private var isShowingPrivacyCover: Bool {
        scenePhase != .active
            && account.state == .signedIn
            && lock.isPINSet
            && !lock.isLocked
            && !lock.isAuthenticating
    }

    private var isShowingSignOutNotice: Binding<Bool> {
        Binding(
            get: { lock.signOutNotice != nil },
            set: { isShowing in
                if !isShowing {
                    lock.signOutNotice = nil
                }
            }
        )
    }

    // Okno je vidět, dokud je ve službě chyba odkazu; zavřením se chyba smaže.
    // Binding(get:set:) spojuje okno s hodnotou ve službě pro účet.
    private var isShowingLinkError: Binding<Bool> {
        Binding(
            get: { account.linkErrorMessage != nil },
            set: { isShowing in
                if !isShowing {
                    account.linkErrorMessage = nil
                }
            }
        )
    }
}

// Co je vidět ve zlomku vteřiny po spuštění, než se zjistí stav přihlášení.
private struct LaunchView: View {
    var body: some View {
        AppLogo(size: 64)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
    }
}

// Kryt v přepínači aplikací: modré pozadí s logem místo obsahu aplikace.
private struct PrivacyCover: View {
    var body: some View {
        AppLogo(size: 80)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { BrandBackground() }
    }
}
