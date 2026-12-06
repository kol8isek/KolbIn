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
    @State private var watchlistService = WatchlistService()

    // Vybraná záložka. Přehled ji mění odkazem „Vše“ u Moje účty (přepne na Portfolia).
    @State private var selectedTab = Tab.overview

    enum Tab {
        case overview, portfolios, watchlist, news, more
    }

    var body: some View {
        // tag u každé záložky říká, která hodnota selectedTab k ní patří.
        TabView(selection: $selectedTab) {
            OverviewView(showPortfolios: { selectedTab = .portfolios })
                .tabItem { Label("Přehled", systemImage: "house") }
                .tag(Tab.overview)
            PortfoliosView()
                .tabItem { Label("Portfolia", systemImage: "briefcase") }
                .tag(Tab.portfolios)
            WatchlistView()
                .tabItem { Label("Sledované", systemImage: "star") }
                .tag(Tab.watchlist)
            NewsView()
                .tabItem { Label("Novinky", systemImage: "newspaper") }
                .tag(Tab.news)
            MoreView()
                .tabItem { Label("Více", systemImage: "square.grid.2x2") }
                .tag(Tab.more)
        }
        .environment(portfolioService)
        .environment(transactionService)
        .environment(marketDataService)
        .environment(watchlistService)
        // Seznamy sledovaných se načtou hned po přihlášení: hvězdička v Detailu aktiva
        // musí vědět, co uživatel sleduje, a telefon ukládá i data sledovaných aktiv.
        .task {
            await watchlistService.load()
        }
        // Úklid cen v telefonu nesmí smazat ceny sledovaných aktiv. initial: true –
        // poprvé hned při zobrazení, pak po každé změně seznamů.
        .onChange(of: watchlistService.watchedAssetIds, initial: true) { _, assetIds in
            marketDataService.watchedAssetIds = assetIds
        }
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
