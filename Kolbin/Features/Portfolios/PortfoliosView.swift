import SwiftUI

// Záložka Portfolia: souhrn všech účtů a pod ním přepínač Účty | Všechny pozice | Složení.
// Účty: seznam účtů u brokerů s jejich hodnotou. Účet jde přidat (+ nahoře nebo
// tlačítkem pod seznamem), klepnutím otevřít Detail účtu a podržením karty upravit nebo
// smazat. Všechny pozice: pozice všech účtů, stejné aktivum ve více účtech v jednom řádku.
// Složení otevře obrazovku Složení portfolia. Stažením seznamu dolů se načtou znovu
// účty, transakce, ceny i kurzy.
struct PortfoliosView: View {
    @Environment(PortfolioService.self) private var service
    @Environment(TransactionService.self) private var transactionService
    @Environment(MarketDataService.self) private var marketData

    @State private var isCreating = false
    // Účet otevřený ve formuláři pro úpravu (nil = formulář není otevřený).
    @State private var editedPortfolio: Portfolio?
    // Účet, u kterého se čeká na potvrzení smazání.
    @State private var portfolioToDelete: Portfolio?
    // Co je pod souhrnem: seznam účtů, nebo všechny pozice.
    @State private var listMode: ListMode = .accounts
    // Je otevřená obrazovka Složení portfolia (čip Složení)?
    @State private var isShowingComposition = false
    // Velikost textu nastavená v telefonu (Dynamic Type).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.bgCanvas))
                .navigationTitle("Portfolia")
                .toolbar {
                    if service.hasLoaded {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                isCreating = true
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel("Přidat účet")
                        }
                    }
                }
                // Klepnutí na kartu (NavigationLink(value:)) otevře Detail účtu.
                .navigationDestination(for: Portfolio.self) { portfolio in
                    PortfolioDetailView(portfolioId: portfolio.id)
                }
                // Klepnutí na pozici v Detailu účtu otevře Detail aktiva.
                .navigationDestination(for: Asset.self) { asset in
                    AssetDetailView(asset: asset)
                }
                .navigationDestination(isPresented: $isShowingComposition) {
                    PortfolioCompositionView()
                }
                .sheet(isPresented: $isCreating) {
                    PortfolioFormView(portfolio: nil)
                }
                // sheet(item:) se otevře, jakmile editedPortfolio není nil, a dostane ho.
                .sheet(item: $editedPortfolio) { portfolio in
                    PortfolioFormView(portfolio: portfolio)
                }
                .portfolioDeleteConfirmation(for: $portfolioToDelete)
                .alert("Účty se nepodařilo obnovit", isPresented: isShowingRefreshError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(service.loadError ?? "")
                }
                // Účty a transakce se načtou při prvním otevření záložky. Dva .task
                // běží souběžně, takže se na sebe nečeká.
                .task {
                    if !service.hasLoaded {
                        await service.load()
                    }
                }
                .task {
                    if !transactionService.hasLoaded {
                        await transactionService.load()
                    }
                }
                // Ceny a kurzy po každé změně transakcí, stejně jako v Detailu účtu.
                .task(id: transactionService.transactions) {
                    await marketData.load(for: transactionService.transactions, assets: transactionService.assets)
                }
        }
    }

    // Načítání, chyba, prázdný seznam, nebo seznam účtů.
    @ViewBuilder private var content: some View {
        if service.hasLoaded {
            if service.portfolios.isEmpty {
                emptyState
            } else {
                list
            }
        } else if let loadError = service.loadError {
            ContentUnavailableView {
                Label("Účty se nepodařilo načíst", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("Zkusit znovu") {
                    Task { await service.load() }
                }
                .buttonStyle(AppButtonStyle(.secondary))
                .frame(maxWidth: 240)
            }
        } else {
            ProgressView()
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Zatím žádné účty", systemImage: "briefcase")
        } description: {
            Text("Přidejte účet u brokera, kde máte investice. Pak do něj zapíšete své nákupy a prodeje.")
        } actions: {
            Button("Přidat účet") {
                isCreating = true
            }
            .buttonStyle(AppButtonStyle(.primary))
            .frame(maxWidth: 240)
        }
    }

    private var list: some View {
        // Souhrn každého účtu z jeho transakcí a souhrn všech účtů dohromady.
        let summaries = transactionService.hasLoaded
            ? PositionCalculator.summaries(transactions: transactionService.transactions,
                                           assets: transactionService.assets,
                                           prices: marketData.prices,
                                           converter: marketData.converter)
            : [:]
        let total = PositionCalculator.combined(Array(summaries.values))
        let isLoadingTransactions = !transactionService.hasLoaded && transactionService.loadError == nil

        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(countText(total))
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))

                if let loadError = transactionService.loadError, !transactionService.hasLoaded {
                    transactionsErrorCard(loadError)
                } else if !summaries.isEmpty {
                    summaryCard(total, isWaiting: isWaitingForPrices(total))
                }

                modeChips

                switch listMode {
                case .accounts:
                    ForEach(service.portfolios) { portfolio in
                        let summary = summaries[portfolio.id]
                        NavigationLink(value: portfolio) {
                            PortfolioCard(portfolio: portfolio, broker: service.broker(for: portfolio),
                                          summary: summary,
                                          isWaiting: isLoadingTransactions || summary.map(isWaitingForPrices) == true)
                        }
                        .buttonStyle(PressableButtonStyle())
                        // Menu po podržení prstu na kartě.
                        .contextMenu {
                            Button("Upravit", systemImage: "pencil") {
                                editedPortfolio = portfolio
                            }
                            Button("Smazat", systemImage: "trash", role: .destructive) {
                                portfolioToDelete = portfolio
                            }
                        }
                    }

                    addButton
                case .positions:
                    allPositions(total, isLoading: isLoadingTransactions)
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 24)
        }
        .refreshable {
            // Vlastní úloha (Task): SwiftUI obnovení stažením někdy přeruší a s ním by se
            // zrušily i rozběhnuté dotazy na server. force: zeptat se serveru i na ceny
            // a kurzy, které má telefon čerstvé.
            await Task {
                await service.load()
                await transactionService.load()
                await marketData.load(for: transactionService.transactions,
                                      assets: transactionService.assets, force: true)
            }.value
        }
    }

    // Při prvním načítání ještě chybí ceny nebo kurzy a čísla by byla jen částečná.
    private func isWaitingForPrices(_ summary: PortfolioSummary) -> Bool {
        marketData.isLoading && (!summary.positionsWithoutPrice.isEmpty || !summary.missingRates.isEmpty)
    }

    // „3 účty · 24 aktiv“. Aktiva se počítají jen držená a každé jednou, i když je ve více
    // účtech. Číslo se formátuje podle nastavení telefonu.
    private func countText(_ total: PortfolioSummary) -> String {
        let count = service.portfolios.count
        var text = "\(count.formatted()) \(czechPlural(count, one: "účet", few: "účty", many: "účtů"))"
        let assetCount = Set(total.positions.filter { $0.quantity > 0 }.map(\.asset.id)).count
        if assetCount > 0 {
            text += " · \(assetCount.formatted()) \(czechPlural(assetCount, one: "aktivum", few: "aktiva", many: "aktiv"))"
        }
        return text
    }

    // MARK: - Přepínač a všechny pozice

    // Co ukazuje seznam pod souhrnem.
    private enum ListMode {
        case accounts, positions
    }

    // Čipy Účty | Všechny pozice | Složení. První dva přepínají seznam pod souhrnem,
    // Složení otevře samostatnou obrazovku. Při velkém písmu se dají posunout do strany.
    private var modeChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "Účty", isSelected: listMode == .accounts) {
                    listMode = .accounts
                }
                Chip(title: "Všechny pozice", isSelected: listMode == .positions) {
                    listMode = .positions
                }
                Chip(title: "Složení", isSelected: false) {
                    isShowingComposition = true
                }
            }
        }
    }

    // Pozice všech účtů v kartě Pozice (stejná jako v Detailu účtu). Stejné aktivum
    // ve více účtech je jeden řádek se součtem kusů a hodnoty.
    @ViewBuilder private func allPositions(_ total: PortfolioSummary, isLoading: Bool) -> some View {
        let positions = PositionCalculator.mergedByAsset(total.positions)
        if isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 120)
        } else if positions.isEmpty {
            Card {
                Text("V účtech zatím nejsou žádné pozice. Nákup zapíšete v detailu účtu.")
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
        } else {
            PositionsCard(positions: positions)
        }
    }

    // MARK: - Souhrn všech účtů

    // Karta z Figmy: celková hodnota v korunách, zisk od nákupu v procentech
    // a dlaždice Nerealizovaný, Realizovaný a Dividendy za letošní rok.
    private func summaryCard(_ total: PortfolioSummary, isWaiting: Bool) -> some View {
        let year = DateOnly.calendar.component(.year, from: DateOnly.today)

        return Card(spacing: 16) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Celková hodnota")
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textSecondary))
                    if isWaiting {
                        ProgressView()
                            .frame(height: 48)
                    } else {
                        Text(total.value, format: .currency(code: "CZK").precision(.fractionLength(0)))
                            .textStyle(.numberHero)
                            .foregroundStyle(Color(.textPrimary))
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                            .numberTransition(value: total.value)
                    }
                }
                Spacer(minLength: 0)
                if !isWaiting, let percent = total.unrealizedPercent {
                    ProfitPercentBadge(percent: percent)
                }
            }

            if !isWaiting {
                // Tři dlaždice vedle sebe; při největším písmu (pro zrakově postižené)
                // by se nevešly, proto jsou pod sebou.
                let layout = dynamicTypeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8))
                    : AnyLayout(HStackLayout(spacing: 8))
                layout {
                    StatTile(title: "Nerealizovaný", value: total.unrealizedProfit, isProfit: true, isCompact: true)
                    StatTile(title: "Realizovaný \(year)", value: total.realizedProfitByYear[year] ?? 0,
                             isProfit: true, isCompact: true)
                    StatTile(title: "Dividendy \(year)", value: total.dividendsByYear[year] ?? 0, isCompact: true)
                }

                // Neúplná čísla: podrobnosti jsou v detailu účtu.
                if let notice = incompleteNotice(total) {
                    Label(notice, systemImage: "exclamationmark.triangle.fill")
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
            }
        }
    }

    // Upozornění pod souhrnem, když čísla nejsou úplná, jinak nil.
    private func incompleteNotice(_ total: PortfolioSummary) -> String? {
        if let loadError = marketData.loadError {
            return loadError
        }
        if !total.positionsWithoutPrice.isEmpty || !total.missingRates.isEmpty {
            return "Některé ceny nebo kurzy chybí, součet není úplný. Podrobnosti jsou v detailu účtu."
        }
        return nil
    }

    // Transakce se nepodařilo načíst – bez nich nejde spočítat hodnotu účtů.
    private func transactionsErrorCard(_ message: String) -> some View {
        Card {
            Label("Hodnotu účtů se nepodařilo spočítat", systemImage: "exclamationmark.triangle")
                .textStyle(.textBold)
                .foregroundStyle(Color(.textPrimary))
            Text(message)
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
            Button("Zkusit znovu") {
                Task { await transactionService.load() }
            }
            .buttonStyle(AppButtonStyle(.secondary))
        }
    }

    // Tlačítko s čárkovaným okrajem pod seznamem, jako ve Figmě. Import výpisu
    // (krok 7.3) se k němu přidá později.
    private var addButton: some View {
        Button {
            isCreating = true
        } label: {
            DashedButtonLabel(title: "Přidat účet", systemImage: "plus")
        }
        .buttonStyle(PressableButtonStyle())
    }

    // Chyba při obnovení stažením dolů. Při prvním načtení se chyba ukáže místo seznamu.
    private var isShowingRefreshError: Binding<Bool> {
        Binding(
            get: { service.hasLoaded && service.loadError != nil },
            set: { isShowing in
                if !isShowing {
                    service.loadError = nil
                }
            }
        )
    }
}

#Preview("Účty") {
    PortfoliosView()
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates))
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Bez účtů · tmavý") {
    PortfoliosView()
        .environment(PortfolioService(portfolios: [], brokers: SampleData.brokers))
        .environment(TransactionService(transactions: [], assets: []))
        .environment(MarketDataService(prices: [], rates: []))
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
        .preferredColorScheme(.dark)
}
