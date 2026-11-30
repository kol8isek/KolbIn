import SwiftUI

// Hlavní obrazovka přihlášeného uživatele: pět záložek dole.
// Ikony jsou ze SF Symbols podle Design/design-system.md. Systém je v liště
// sám ukáže vyplněné a vybranou záložku obarví barvou aplikace (AccentColor).
struct MainTabView: View {
    // Služba pro účty patří přihlášenému uživateli: vznikne se záložkami a po odhlášení
    // zanikne i s jeho daty. Do prostředí ji dostanou všechny záložky.
    @State private var portfolioService = PortfolioService()
    @State private var transactionService = TransactionService()
    @State private var marketDataService = MarketDataService()

    var body: some View {
        TabView {
            OverviewView()
                .tabItem { Label("Přehled", systemImage: "house") }
            PortfoliosView()
                .tabItem { Label("Portfolia", systemImage: "briefcase") }
            WatchlistView()
                .tabItem { Label("Sledované", systemImage: "star") }
            NewsView()
                .tabItem { Label("Novinky", systemImage: "newspaper") }
            MoreView()
                .tabItem { Label("Více", systemImage: "square.grid.2x2") }
        }
        .environment(portfolioService)
        .environment(transactionService)
        .environment(marketDataService)
    }
}

// Dočasná náplň záložky, než obrazovka vznikne. Říká, ve kterém kroku plánu přibude.
// ContentUnavailableView je systémové sdělení „tady zatím nic není“ (ikona, nadpis, text).
struct ComingSoonView: View {
    let title: String
    let systemImage: String
    let step: String

    var body: some View {
        ContentUnavailableView {
            Label("Připravujeme", systemImage: systemImage)
        } description: {
            Text("Obrazovka \(title) přibude v kroku \(step).")
        }
    }
}

#Preview {
    MainTabView()
        .environment(AccountService())
        .environment(AppLockService())
}
