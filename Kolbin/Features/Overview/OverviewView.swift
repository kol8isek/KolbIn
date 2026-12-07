import SwiftUI

// Záložka Přehled podle Figmy: celková hodnota všech účtů se ziskem a grafem za zvolené
// období, rychlá akce Transakce, karty Moje účty a Dnešní pohyby. Hledací pole pod
// nadpisem hledá aktiva: klepnutím na pole začne hledání, systém ukáže Zrušit a místo
// obsahu Přehledu výsledky. Stažením dolů se načtou znovu účty, transakce, ceny i kurzy.
// Graf 1D ukazuje hodnotu všech účtů během posledního obchodního dne; ceny během dne
// se načtou, až když uživatel 1D zvolí. Karta Složení portfolia ukazuje podíly podle
// typu aktiva, „Detail“ otevře obrazovku Složení portfolia.
// Novinky (6.1), zvonek s upozorněními a další rychlé akce (5.2, 7.2, 7.3) přibudou
// v dalších krocích.
struct OverviewView: View {
    // Klepnutí na „Vše“ u Moje účty přepne na záložku Portfolia (přepíná MainTabView).
    var showPortfolios: () -> Void = {}

    @Environment(PortfolioService.self) private var portfolioService
    @Environment(TransactionService.self) private var transactionService
    @Environment(MarketDataService.self) private var marketData
    @Environment(\.locale) private var locale

    @State private var searchText = ""
    // Je hledání aktivní (pole má kurzor nebo jsou vidět výsledky)?
    @State private var isSearching = false
    // Období grafu; výchozí rok jako ve Figmě.
    @State private var period: ChartPeriod = .year
    @State private var isAddingTransaction = false
    // Je otevřená obrazovka Složení portfolia (klepnutí na „Detail“ v kartě Složení)?
    @State private var isShowingComposition = false
    // Ceny během posledního obchodního dne držených aktiv pro graf 1D.
    @State private var intraday: [Int: [IntradayPoint]] = [:]
    // Kolik načítání cen během dne právě běží – při rychlém přepínání se mohou překrývat.
    @State private var runningIntradayLoads = 0
    @State private var intradayError: String?

    // Kolik nejvíc pozic ukáže Dnešní pohyby.
    private let movesCount = 5

    var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    AssetSearchResultsView(query: searchText)
                } else {
                    content
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle("Přehled")
            // Systémové hledací pole. .always: pole je vidět pořád, i bez posunutí obrazovky.
            .searchable(text: $searchText,
                        isPresented: $isSearching,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Hledat akcie, ETF, kryptoměny…")
            // Tickery a ISINy by klávesnice opravovala a psala s velkým písmenem na začátku.
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            // Klepnutí na výsledek hledání nebo na pozici (NavigationLink(value:)) otevře Detail aktiva.
            .navigationDestination(for: Asset.self) { asset in
                AssetDetailView(asset: asset)
            }
            // Klepnutí na kartu v Moje účty otevře Detail účtu.
            .navigationDestination(for: Portfolio.self) { portfolio in
                PortfolioDetailView(portfolioId: portfolio.id)
            }
            .navigationDestination(isPresented: $isShowingComposition) {
                PortfolioCompositionView()
            }
            .sheet(isPresented: $isAddingTransaction) {
                // S jediným účtem je rovnou vybraný, jinak ho uživatel vybere ve formuláři.
                let portfolios = portfolioService.portfolios
                TransactionFormView(transaction: nil, asset: nil,
                                    portfolioId: portfolios.count == 1 ? portfolios.first?.id : nil)
            }
            // Účty a transakce se načtou při prvním otevření. Dva .task běží souběžně.
            .task {
                if !portfolioService.hasLoaded {
                    await portfolioService.load()
                }
            }
            .task {
                if !transactionService.hasLoaded {
                    await transactionService.load()
                }
            }
            // Ceny, kurzy a historie cen pro graf po každé změně transakcí.
            .task(id: transactionService.transactions) {
                await marketData.load(for: transactionService.transactions, assets: transactionService.assets,
                                      includeHistory: true)
            }
            // Ceny během dne pro graf 1D: při zvolení 1D a po změně držených aktiv.
            // Mimo 1D je id prázdný seznam a nenačte se nic.
            .task(id: period == .day ? heldAssetIds : []) {
                guard period == .day else { return }
                await loadIntraday(force: false)
            }
        }
    }

    // Načítání, chyba, prázdný Přehled, nebo Přehled s čísly.
    @ViewBuilder private var content: some View {
        if transactionService.hasLoaded && portfolioService.hasLoaded {
            if transactionService.transactions.isEmpty {
                emptyState
            } else {
                dashboard
            }
        } else if let loadError = transactionService.loadError ?? portfolioService.loadError {
            ContentUnavailableView {
                Label("Přehled se nepodařilo načíst", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("Zkusit znovu") {
                    Task { await reload() }
                }
                .buttonStyle(AppButtonStyle(.secondary))
                .frame(maxWidth: 240)
            }
        } else {
            ProgressView()
        }
    }

    // Bez transakcí není co ukázat: nabídne zápis prvního nákupu, nebo založení účtu.
    private var emptyState: some View {
        let hasPortfolios = !portfolioService.portfolios.isEmpty
        return ContentUnavailableView {
            Label("Zatím tu nic není", systemImage: "chart.bar")
        } description: {
            Text(hasPortfolios
                 ? "Zapište svůj první nákup. Přehled pak ukáže hodnotu a zisk všech účtů."
                 : "Přidejte účet u brokera a zapište do něj své nákupy. Přehled pak ukáže hodnotu a zisk všech účtů.")
        } actions: {
            Button(hasPortfolios ? "Zapsat transakci" : "Přidat účet") {
                if hasPortfolios {
                    isAddingTransaction = true
                } else {
                    showPortfolios()
                }
            }
            .buttonStyle(AppButtonStyle(.primary))
            .frame(maxWidth: 240)
        }
    }

    // MARK: - Přehled s čísly

    private var dashboard: some View {
        let today = DateOnly.today
        let transactions = transactionService.transactions
        let firstTrade = transactions.map(\.tradeDate).min() ?? today
        // Souhrn každého účtu dnes a všech účtů dohromady (stejně jako na Portfoliích).
        let summaries = PositionCalculator.summaries(transactions: transactions, assets: transactionService.assets,
                                                     prices: marketData.prices, converter: marketData.converter)
        let total = PositionCalculator.combined(Array(summaries.values))
        let chart = chartData(firstTrade: firstTrade, today: today)
        let isWaiting = isWaitingForPrices(total)

        return ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    // „Sobota 5. prosince“ – ve Figmě je datum nad nadpisem.
                    Text(todayTitle)
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))

                    OverviewHeroCard(value: total.value, performance: chart.performance, step: chart.step,
                                     period: $period, isWaiting: isWaiting,
                                     isLoadingChart: runningIntradayLoads > 0)

                    if !isWaiting, let notice = incompleteNotice(total) {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .textStyle(.descriptionRegular)
                            .foregroundStyle(Color(.textSecondary))
                    }
                }

                if !portfolioService.portfolios.isEmpty {
                    quickActions
                    accountsSection(summaries: summaries, today: today, isWaiting: isWaiting)
                }

                if !isWaiting {
                    compositionSection(summaries: summaries)
                }

                movesSection(summaries: summaries)
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 24)
        }
        .refreshable {
            // Vlastní úloha (Task): SwiftUI obnovení stažením někdy přeruší a s ním by se
            // zrušily i rozběhnuté dotazy na server.
            await Task { await reload() }.value
        }
    }

    // Rychlé akce pod grafem. Zatím jen Transakce; Import, Upozornění a Daně přibudou
    // v krocích 7.3, 5.2 a 7.2.
    private var quickActions: some View {
        HStack(spacing: 0) {
            QuickActionButton(title: "Transakce", systemImage: "plus") {
                isAddingTransaction = true
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Moje účty

    // Karty účtů vedle sebe, posouvají se do strany. Klepnutí otevře Detail účtu,
    // „Vše“ přepne na záložku Portfolia.
    private func accountsSection(summaries: [Int: PortfolioSummary], today: Date, isWaiting: Bool) -> some View {
        let portfolios = portfolioService.portfolios
        let yearStart = PortfolioHistory.startDate(for: .year, firstTrade: today, today: today)
        let weeks = PortfolioHistory.yearWeeks(today: today)

        return VStack(alignment: .leading, spacing: 4) {
            SectionHeader(title: "Moje účty", actionTitle: "Vše (\(portfolios.count.formatted()))",
                          action: showPortfolios)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(portfolios) { portfolio in
                        // Hodnota účtu po týdnech a zisk za poslední rok jen z transakcí tohoto účtu.
                        let year = PortfolioHistory.performance(
                            start: yearStart, columns: weeks,
                            transactions: transactionService.transactions(inPortfolio: portfolio.id),
                            assets: transactionService.assets, latest: marketData.prices,
                            history: marketData.history, converter: marketData.converter)
                        NavigationLink(value: portfolio) {
                            AccountValueCard(portfolio: portfolio, broker: portfolioService.broker(for: portfolio),
                                             value: summaries[portfolio.id]?.value, points: year.points,
                                             yearPercent: year.percent, isWaiting: isWaiting)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
                // Okraje uvnitř posouvané plochy: karty začínají zarovnané s obsahem,
                // ale při posouvání dojedou až k okraji obrazovky. Svisle místo pro stín.
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.vertical, 8)
            }
            .padding(.horizontal, -Spacing.screenPadding)
        }
    }

    // MARK: - Složení portfolia

    // Karta s podíly podle typu aktiva. Bez oceněných pozic (žádné ceny) se nezobrazí.
    @ViewBuilder private func compositionSection(summaries: [Int: PortfolioSummary]) -> some View {
        let portfolios = portfolioService.portfolios
        let slices = PortfolioComposition.slices(by: .type, summaries: summaries, portfolios: portfolios)
        if !slices.isEmpty {
            OverviewCompositionCard(
                slices: slices,
                assetCount: PortfolioComposition.groups(by: .asset, summaries: summaries,
                                                        portfolios: portfolios).count,
                showDetail: { isShowingComposition = true })
        }
    }

    // MARK: - Dnešní pohyby

    // Pozice, jejichž cena se za poslední obchodní den změnila nejvíc (nahoru i dolů).
    @ViewBuilder private func movesSection(summaries: [Int: PortfolioSummary]) -> some View {
        let moves = dailyMoves(summaries: summaries)
        if !moves.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Dnešní pohyby")

                Card(padding: 0, spacing: 0) {
                    ForEach(moves) { move in
                        NavigationLink(value: move.position.asset) {
                            AssetRow(ticker: move.position.asset.displaySymbol,
                                     name: move.position.asset.name,
                                     detail: move.detail,
                                     value: move.position.value,
                                     currencyCode: "CZK",
                                     change: move.change)
                        }
                        .buttonStyle(PressableButtonStyle())

                        if move.id != moves.last?.id {
                            RowDivider(leading: 72)
                        }
                    }
                }
            }
        }
    }

    // Držené pozice všech účtů se změnou ceny za poslední obchodní den, seřazené podle
    // velikosti změny. Stejné aktivum ve dvou účtech je tu dvakrát (jako ve Figmě
    // „8 ks · Trading 212“).
    private func dailyMoves(summaries: [Int: PortfolioSummary]) -> [DailyMove] {
        var moves: [DailyMove] = []
        for portfolio in portfolioService.portfolios {
            for position in summaries[portfolio.id]?.positions ?? [] where position.quantity > 0 {
                guard let price = position.price,
                      let change = PortfolioHistory.dailyChange(latest: price,
                                                                history: marketData.history[position.asset.id] ?? [])
                else { continue }
                let quantity = position.quantity.formatted(.number.precision(.fractionLength(0...8)).locale(locale))
                moves.append(DailyMove(id: "\(portfolio.id)-\(position.asset.id)", position: position,
                                       detail: "\(quantity) \(position.asset.quantityUnit) · \(portfolio.name)",
                                       change: change))
            }
        }
        return Array(moves.sorted { abs($0.change) > abs($1.change) }.prefix(movesCount))
    }

    // MARK: - Graf

    // Graf a zisk za zvolené období a krok sloupců grafu. 1D se počítá z cen během dne
    // (IntradayChart), ostatní období z denních cen (PortfolioHistory).
    // performance je nil, když pro 1D ceny během dne zatím nejsou.
    private func chartData(firstTrade: Date, today: Date) -> (performance: PeriodPerformance?, step: ColumnStep) {
        let transactions = transactionService.transactions
        if period == .day {
            let day = IntradayChart.performance(transactions: transactions, assets: transactionService.assets,
                                                latest: marketData.prices, history: marketData.history,
                                                intraday: intraday, converter: marketData.converter)
            return (day?.performance, day?.step ?? .minutes(15))
        }
        let columns = PortfolioHistory.columns(for: period, firstTrade: firstTrade, today: today)
        let performance = PortfolioHistory.performance(
            start: PortfolioHistory.startDate(for: period, firstTrade: firstTrade, today: today),
            columns: columns.dates, transactions: transactions, assets: transactionService.assets,
            latest: marketData.prices, history: marketData.history, converter: marketData.converter)
        return (performance, columns.step)
    }

    // Aktiva, která uživatel teď drží v některém účtu (seřazená, aby se dala porovnat).
    private var heldAssetIds: [Int] {
        let summaries = PositionCalculator.summaries(transactions: transactionService.transactions,
                                                     assets: transactionService.assets,
                                                     prices: marketData.prices, converter: marketData.converter)
        let total = PositionCalculator.combined(Array(summaries.values))
        return Set(total.positions.filter { $0.quantity > 0 }.map(\.asset.id)).sorted()
    }

    // Načte ceny během dne držených aktiv. Nejdřív ukáže, co má telefon; server se
    // do 15 minut od poslední kontroly neptá (force: zeptat se i tak).
    private func loadIntraday(force: Bool) async {
        let assetIds = heldAssetIds
        guard !assetIds.isEmpty else { return }
        intraday = marketData.cachedIntraday(for: assetIds, isTracked: true)
        runningIntradayLoads += 1
        defer { runningIntradayLoads -= 1 }
        do {
            intraday = try await marketData.loadIntraday(for: assetIds, isTracked: true, force: force)
            intradayError = nil
        } catch where error.isCancellation || Task.isCancelled {
            // Zrušené načítání (jiné období, odchod z obrazovky) není chyba.
        } catch {
            intradayError = error is URLError
                ? "Nejste připojeni k internetu. Průběh dne je naposledy uložený."
                : "Průběh dne se nepodařilo načíst. Zkuste to prosím znovu."
        }
    }

    // MARK: - Pomocné funkce

    // „Sobota 5. prosince“ podle nastavení telefonu, s velkým písmenem na začátku.
    private var todayTitle: String {
        let text = Date().formatted(Date.FormatStyle(locale: locale).weekday(.wide).day().month(.wide))
        return text.prefix(1).uppercased(with: locale) + text.dropFirst()
    }

    // Při prvním načítání ještě chybí ceny nebo kurzy a čísla by byla jen částečná.
    private func isWaitingForPrices(_ summary: PortfolioSummary) -> Bool {
        marketData.isLoading && (!summary.positionsWithoutPrice.isEmpty || !summary.missingRates.isEmpty)
    }

    // Upozornění pod grafem, když čísla nejsou úplná, jinak nil.
    private func incompleteNotice(_ total: PortfolioSummary) -> String? {
        if let loadError = marketData.loadError {
            return loadError
        }
        if period == .day, let intradayError {
            return intradayError
        }
        if !total.positionsWithoutPrice.isEmpty || !total.missingRates.isEmpty {
            return "Některé ceny nebo kurzy chybí, součet není úplný. Podrobnosti jsou v detailu účtu."
        }
        return nil
    }

    // Načte znovu účty, transakce a s nimi ceny, kurzy, historii a u grafu 1D i ceny
    // během dne. Serveru se zeptá i na data, která má telefon čerstvá.
    private func reload() async {
        await portfolioService.load()
        await transactionService.load()
        await marketData.load(for: transactionService.transactions, assets: transactionService.assets,
                              force: true, includeHistory: true)
        if period == .day {
            await loadIntraday(force: true)
        }
    }
}

// Jeden řádek Dnešních pohybů: pozice v jednom účtu a změna ceny za den.
private struct DailyMove: Identifiable {
    let id: String            // účet a aktivum, např. „3-14“
    let position: Position
    let detail: String        // „8 ks · Trading 212“
    let change: Decimal       // 0,032 = 3,2 %
}

// Rychlá akce pod grafem: kulaté tlačítko s ikonou a popisek pod ním (Figma).
private struct QuickActionButton: View {
    let title: String
    let systemImage: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                Image(systemName: systemImage)
                    .iconFont(size: 22, weight: .medium)
                    .foregroundStyle(Color(.textPrimary))
                    .frame(width: 56, height: 56)
                    .background {
                        Circle()
                            .fill(Color(.bgSurface))
                            .cardShadow()
                    }
                Text(title)
                    .textStyle(.descriptionBold)
                    .foregroundStyle(Color(.textSecondary))
                    .lineLimit(1)
            }
            .frame(minWidth: 72)
        }
        .buttonStyle(PressableButtonStyle())
    }
}

#Preview("Přehled") {
    OverviewView()
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates,
                                       history: SampleData.priceHistory, intraday: SampleData.intraday))
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Bez transakcí · tmavý") {
    OverviewView()
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: [], assets: []))
        .environment(MarketDataService(prices: [], rates: []))
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
        .preferredColorScheme(.dark)
}
