import SwiftUI

// Kořenová obrazovka: podle stavu přihlášení ukáže, co má uživatel vidět.
// Když služba pro účet změní stav, SwiftUI tuto obrazovku samo překreslí.
struct RootView: View {
    // Služba pro účet, kterou do prostředí vložil MainApp.
    @Environment(AccountService.self) private var account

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
                MainTabView()
            case .settingNewPassword:
                NewPasswordView()
            }
        }
        // Přechod mezi obrazovkami se krátce prolne.
        .animation(.easeInOut(duration: 0.25), value: account.state)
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
