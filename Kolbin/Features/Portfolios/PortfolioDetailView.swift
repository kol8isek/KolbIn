import SwiftUI

// Detail účtu podle Figmy: logo, hodnota účtu v korunách a nerealizovaný zisk, karta
// s částkami (Vloženo, zisky, dividendy), pozice a tlačítko Transakce. Vpravo nahoře
// menu … s Upravit a Smazat. Všechno se počítá z transakcí, posledních cen a kurzů ČNB
// (PositionCalculator). Graf a změna „za rok“ přibudou s grafy (krok 4.x),
// Import výpisu v kroku 7.3.
struct PortfolioDetailView: View {
    let portfolioId: Int

    @Environment(PortfolioService.self) private var service
    @Environment(TransactionService.self) private var transactionService
    @Environment(MarketDataService.self) private var marketData
    @Environment(\.dismiss) private var dismiss

    @State private var isEditing = false
    @State private var portfolioToDelete: Portfolio?

    // Aktuální verze účtu ze služby. Obrazovka dostane jen id, takže se po úpravě
    // sama překreslí s novými údaji.
    private var portfolio: Portfolio? {
        service.portfolios.first { $0.id == portfolioId }
    }

    private var transactions: [Transaction] {
        transactionService.transactions(inPortfolio: portfolioId)
    }

    var body: some View {
        Group {
            if let portfolio {
                content(for: portfolio)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.bgCanvas))
        .navigationTitle(portfolio?.name ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let portfolio {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Upravit", systemImage: "pencil") {
                            isEditing = true
                        }
                        Button("Smazat", systemImage: "trash", role: .destructive) {
                            portfolioToDelete = portfolio
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .accessibilityLabel("Další akce")
                }
            }
        }
        .sheet(isPresented: $isEditing) {
            if let portfolio {
                PortfolioFormView(portfolio: portfolio)
            }
        }
        // Po smazání se detail zavře a uživatel je zpátky v seznamu.
        .portfolioDeleteConfirmation(for: $portfolioToDelete) {
            dismiss()
        }
        .task {
            if !transactionService.hasLoaded {
                await transactionService.load()
            }
        }
        // Ceny a kurzy se načtou po každé změně transakcí (nové aktivum, jiné datum).
        // Načítají se pro všechny transakce uživatele: telefon si drží data všech jeho
        // aktiv a z telefonu je to hned, na server jde dotaz, jen když něco chybí.
        .task(id: transactionService.transactions) {
            await marketData.load(for: transactionService.transactions, assets: transactionService.assets)
        }
    }

    private func content(for portfolio: Portfolio) -> some View {
        let summary = PositionCalculator.summary(transactions: transactions,
                                                 assets: transactionService.assets,
                                                 prices: marketData.prices,
                                                 converter: marketData.converter)
        // Při prvním načítání ještě chybí ceny nebo kurzy a čísla by byla jen částečná
        // (server může u nového aktiva chvíli stahovat jeho historii).
        let isWaitingForPrices = marketData.isLoading
            && (summary.positions.contains { $0.price == nil } || !summary.missingRates.isEmpty)
        // Bez transakcí není z čeho počítat: buď se ještě načítají, nebo se načíst nepodařily.
        let isWaiting = transactionService.hasLoaded ? isWaitingForPrices : transactionService.loadError == nil

        return ScrollView {
            VStack(spacing: 24) {
                header(portfolio, summary: summary, isWaiting: isWaiting)

                if !transactionService.hasLoaded {
                    if let loadError = transactionService.loadError {
                        loadErrorCard(loadError)
                    }
                } else if transactions.isEmpty {
                    emptyCard
                } else if !isWaiting {
                    // Částky a pozice až s načtenými cenami a kurzy (během načítání
                    // je v hlavičce kolečko).
                    warnings(summary)
                    PortfolioStatsCard(summary: summary)
                    if !summary.positions.isEmpty {
                        PositionsCard(positions: summary.positions)
                    }
                }

                // Transakce účtu (Import výpisu přibude v kroku 7.3).
                NavigationLink {
                    TransactionsView(portfolioId: portfolio.id)
                } label: {
                    Label("Transakce", systemImage: "arrow.left.arrow.right")
                }
                .buttonStyle(AppButtonStyle(.secondary))
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 24)
        }
        // Stažením dolů se načtou znovu transakce i ceny a kurzy.
        .refreshable {
            // Načítání běží ve vlastní úloze (Task): SwiftUI obnovení stažením někdy přeruší
            // a s ním by se zrušily i rozběhnuté dotazy na server.
            // force: zeptat se serveru i na data, která má telefon čerstvá.
            await Task {
                await transactionService.load()
                await marketData.load(for: transactionService.transactions,
                                      assets: transactionService.assets, force: true)
            }.value
        }
    }

    // MARK: - Hlavička

    private func header(_ portfolio: Portfolio, summary: PortfolioSummary, isWaiting: Bool) -> some View {
        let broker = service.broker(for: portfolio)
        let date = portfolio.createdAt.formatted(date: .numeric, time: .omitted)
        let subtitle = (portfolio.detailParts(broker: broker) + ["založeno \(date)"]).joined(separator: " · ")

        return VStack(spacing: 10) {
            PortfolioLogo(portfolio: portfolio, broker: broker, size: 64)

            if isWaiting {
                ProgressView()
                    .frame(height: 48)
            } else if transactionService.hasLoaded {
                // Hodnota účtu v korunách, celá čísla jako ve Figmě.
                Text(summary.value, format: .currency(code: "CZK").precision(.fractionLength(0)))
                    .textStyle(.numberHero)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .numberTransition(value: summary.value)

                if let percent = summary.unrealizedPercent {
                    profitBadge(profit: summary.unrealizedProfit, percent: percent)
                }
            }

            Text(subtitle)
                .textStyle(.descriptionRegular)
                .foregroundStyle(Color(.textSecondary))
                .multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    // „▲ 76 120 Kč · 14,2 %  od nákupu“ – nerealizovaný zisk držených pozic.
    // Směr ukazuje trojúhelník, proto jsou čísla bez znaménka (jako ve Figmě).
    private func profitBadge(profit: Decimal, percent: Decimal) -> some View {
        let amount = abs(profit).formatted(.currency(code: "CZK").precision(.fractionLength(0)))
        let share = abs(percent).formatted(.percent.precision(.fractionLength(1)))
        let isLoss = profit < 0

        return HStack(spacing: 8) {
            Badge("\(amount) · \(share)", kind: isLoss ? .negative : .positive,
                  icon: isLoss ? "arrowtriangle.down.fill" : "triangle.fill")
            Text("od nákupu")
                .textStyle(.descriptionRegular)
                .foregroundStyle(Color(.textTertiary))
        }
        // VoiceOver trojúhelník nevidí, dostane proto čísla se znaménkem.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Zisk od nákupu \(profit.formatted(.currency(code: "CZK").precision(.fractionLength(0)).sign(strategy: .always()))), \(percent.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())))"))
    }

    // MARK: - Prázdný účet, chyba a upozornění

    // Transakce se nepodařilo načíst. Nula místo hodnoty by vypadala, jako by účet nic neměl.
    private func loadErrorCard(_ message: String) -> some View {
        Card {
            Label("Transakce se nepodařilo načíst", systemImage: "exclamationmark.triangle")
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

    private var emptyCard: some View {
        Card {
            Label("Zatím žádné transakce", systemImage: "arrow.left.arrow.right")
                .textStyle(.textBold)
                .foregroundStyle(Color(.textPrimary))
            Text("Zapište první nákup a uvidíte tu pozice, hodnotu a zisk účtu.")
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
        }
    }

    // Upozornění, když čísla nejsou úplná: chybí cena, kurz, nebo se prodalo víc, než bylo.
    @ViewBuilder private func warnings(_ summary: PortfolioSummary) -> some View {
        let messages = warningMessages(summary)
        if !messages.isEmpty {
            Card(spacing: 8) {
                ForEach(messages, id: \.self) { message in
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textPrimary))
                        .labelStyle(WarningLabelStyle())
                }
            }
        }
    }

    private func warningMessages(_ summary: PortfolioSummary) -> [String] {
        var messages: [String] = []
        // Nepovedené obnovení. Bez internetu selže obojí, stačí jedna hláška.
        if let loadError = marketData.loadError ?? transactionService.loadError {
            messages.append(loadError)
        }
        let withoutPrice = summary.positionsWithoutPrice.map(\.asset.name)
        if !withoutPrice.isEmpty {
            messages.append("Bez ceny: \(withoutPrice.joined(separator: ", ")). Jejich hodnota není v součtu.")
        }
        // U každé měny stačí první den, pro který kurz chybí.
        var reportedCurrencies = Set<String>()
        for missing in summary.missingRates where !reportedCurrencies.contains(missing.currency) {
            reportedCurrencies.insert(missing.currency)
            messages.append("Chybí kurz ČNB pro \(missing.currency) k \(DateOnly.formatted(missing.date)). "
                            + "Částky v této měně nemusí být úplné.")
        }
        for position in summary.positions where position.hasOversell {
            messages.append("U aktiva \(position.asset.name) je prodáno víc kusů, než bylo koupeno. Zkontrolujte transakce.")
        }
        return messages
    }
}

// Ikona upozornění oranžově, text vedle ní.
private struct WarningLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon
                .foregroundStyle(Color(.statusWarning))
            configuration.title
        }
    }
}

#Preview {
    NavigationStack {
        PortfolioDetailView(portfolioId: 1)
    }
    .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
    .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
    .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
