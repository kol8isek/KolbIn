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
                // DOČASNĚ do kroku 1.1: testovací přihlášení místo obrazovky Úvod.
                ContentView()
            case .offline:
                OfflineView()
            case .signedIn:
                MainTabView()
            }
        }
        // Přechod mezi obrazovkami se krátce prolne.
        .animation(.easeInOut(duration: 0.25), value: account.state)
        // .task spustí poslouchání změn přihlášení, jakmile se obrazovka objeví.
        .task {
            await account.start()
        }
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
