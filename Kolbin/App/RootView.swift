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
    // Okno nad celou aplikací pro obrazovku Odemknutí a kryt.
    @State private var coverWindow = CoverWindow()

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
        // Přechod mezi obrazovkami se krátce prolne.
        .animation(.easeInOut(duration: 0.25), value: account.state)
        .animation(.easeInOut(duration: 0.25), value: lock.isPINSet)
        // Odchod z aplikace a návrat: služba zámku podle toho aplikaci zamkne.
        // initial: true = spustí se i hned na začátku, ne až při první změně.
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .background:
                lock.appMovedToBackground()
            case .active:
                lock.appBecameActive()
            default:
                break
            }
        }
        // Zamčená aplikace nebo kryt: ukáže se okno nad celou aplikací.
        .onChange(of: cover, initial: true) {
            updateCoverWindow()
        }
        // Po odhlášení (i vynuceném) se smaže PIN, volby zámku a kopie tržních dat
        // v telefonu a zruší se kontrola upozornění na pozadí i jejich notifikace –
        // další uživatel začíná načisto.
        .onChange(of: account.state) { _, state in
            if state == .signedOut {
                resetUserData()
            }
        }
        // Odkaz pro obnovu hesla jiného účtu přihlásí jiného uživatele bez odhlášení.
        // PIN a kopie dat patřily tomu předchozímu, proto se smažou stejně jako při odhlášení.
        .onChange(of: account.userId) { oldId, newId in
            if let oldId, let newId, oldId != newId {
                resetUserData()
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
        // Vysvětlení, když přihlášení ukončil server (uživatel se sám neodhlásil).
        .alert("Přihlášení skončilo", isPresented: Bindable(account).isShowingSessionEnded) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Přihlášení v tomto telefonu skončilo, například po změně hesla nebo smazání účtu na jiném zařízení. Přihlaste se prosím znovu.")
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
    // Zamčená aplikace má přes záložky okno s obrazovkou Odemknutí. Záložky pod ním zůstávají,
    // takže po odemknutí je uživatel tam, kde skončil (i v rozepsaném formuláři).
    @ViewBuilder private var signedInContent: some View {
        if lock.isPINSet {
            MainTabView()
        } else {
            NavigationStack {
                SecuritySetupView(isOnboarding: true)
            }
        }
    }

    // Smaže v telefonu všechno, co patřilo odhlášenému uživateli.
    private func resetUserData() {
        lock.reset()
        MarketDataCache.shared.deleteAll()
        AlertNotifications.cancelBackgroundCheck()
        AlertNotifications.removeAll()
    }

    // MARK: - Okno nad aplikací

    private enum Cover {
        case unlock   // obrazovka Odemknutí
        case privacy  // kryt v přepínači aplikací: místo čísel z portfolia je v náhledu logo
    }

    // Co má být přes celou aplikaci, nebo nil, když nic.
    private var cover: Cover? {
        guard account.state == .signedIn, lock.isPINSet else { return nil }
        if lock.isLocked {
            return .unlock
        }
        // Kryt ne během ověření Face ID – to je přes aplikaci jen systémové okno.
        return scenePhase != .active && !lock.isAuthenticating ? .privacy : nil
    }

    private func updateCoverWindow() {
        switch cover {
        case .unlock:
            // Klávesnici kreslí iOS i nad tímhle oknem, proto se musí schovat zvlášť.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                            to: nil, from: nil, for: nil)
            coverWindow.show(UnlockView().environment(account).environment(lock))
        case .privacy:
            coverWindow.show(PrivacyCover())
        case nil:
            coverWindow.hide()
        }
    }

    // MARK: - Hlášení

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
