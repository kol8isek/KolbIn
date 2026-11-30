import SwiftUI

// Záložka Portfolia: seznam účtů u brokerů.
// Účet jde přidat (+ nahoře nebo tlačítkem pod seznamem), klepnutím otevřít Detail účtu
// a podržením karty upravit nebo smazat. Stažením seznamu dolů se účty načtou znovu.
// Souhrnná karta, hodnoty, grafy a přepínač Účty | Všechny pozice | Složení přibudou
// v krocích 2.4, 4.x a 4.4, až budou transakce a ceny.
struct PortfoliosView: View {
    @Environment(PortfolioService.self) private var service

    @State private var isCreating = false
    // Účet otevřený ve formuláři pro úpravu (nil = formulář není otevřený).
    @State private var editedPortfolio: Portfolio?
    // Účet, u kterého se čeká na potvrzení smazání.
    @State private var portfolioToDelete: Portfolio?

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
                // Účty se načtou při prvním otevření záložky.
                .task {
                    if !service.hasLoaded {
                        await service.load()
                    }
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
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(countText)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))

                ForEach(service.portfolios) { portfolio in
                    NavigationLink(value: portfolio) {
                        PortfolioCard(portfolio: portfolio, broker: service.broker(for: portfolio))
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
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 24)
        }
        .refreshable {
            await service.load()
        }
    }

    // „1 účet“, „3 účty“, „5 účtů“. Číslo se formátuje podle nastavení telefonu.
    private var countText: String {
        let count = service.portfolios.count
        return "\(count.formatted()) \(czechPlural(count, one: "účet", few: "účty", many: "účtů"))"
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
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Bez účtů · tmavý") {
    PortfoliosView()
        .environment(PortfolioService(portfolios: [], brokers: SampleData.brokers))
        .environment(TransactionService(transactions: [], assets: []))
        .environment(MarketDataService(prices: [], rates: []))
        .preferredColorScheme(.dark)
}
