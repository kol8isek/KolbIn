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
    @State private var alertService = PriceAlertService()
    // Fáze aplikace (na obrazovce, na pozadí) – podle ní se kontrolují upozornění.
    @Environment(\.scenePhase) private var scenePhase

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
        .environment(alertService)
        // Seznamy sledovaných a cenová upozornění se načtou hned po přihlášení: hvězdička
        // a zvonek v Detailu aktiva musí vědět, co uživatel sleduje, a telefon ukládá
        // i data sledovaných aktiv. async let: oba dotazy běží současně, ne po sobě.
        // Potom se upozornění rovnou zkontrolují podle aktuálních cen.
        .task {
            async let lists: Void = watchlistService.load()
            async let alerts: Void = alertService.load()
            _ = await (lists, alerts)
            await checkAlerts()
        }
        // Úklid cen v telefonu nesmí smazat ceny sledovaných aktiv ani aktiv s upozorněním.
        // initial: true – poprvé hned při zobrazení, pak po každé změně.
        .onChange(of: trackedAssetIds, initial: true) { _, assetIds in
            marketDataService.watchedAssetIds = assetIds
        }
        // Návrat do aplikace: kontrola upozornění (cena se mezitím mohla změnit).
        // Odchod na pozadí: když nějaké upozornění čeká, iOS se požádá o kontrolu
        // na pozadí, jinak se naplánovaná kontrola zruší.
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await checkAlerts() }
            case .background:
                if alertService.hasWaitingAlerts {
                    AlertNotifications.scheduleBackgroundCheck()
                } else {
                    AlertNotifications.cancelBackgroundCheck()
                }
            default:
                break
            }
        }
    }

    // Aktiva ve watchlistech a aktiva s nesplněným upozorněním; nil, dokud se obojí nenačte.
    private var trackedAssetIds: Set<Int>? {
        guard let watched = watchlistService.watchedAssetIds,
              let alerts = alertService.trackedAssetIds else { return nil }
        return watched.union(alerts)
    }

    // Zjistí, jestli uživatel nezakázal notifikace, a zkontroluje upozornění. Upozornění
    // se pokaždé načtou znovu ze serveru – mezitím je mohl změnit jiný telefon téhož
    // uživatele. Bez internetu zůstanou dříve načtená.
    private func checkAlerts() async {
        await alertService.load()
        await alertService.refreshNotificationStatus()
        await alertService.check(marketData: marketDataService)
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
