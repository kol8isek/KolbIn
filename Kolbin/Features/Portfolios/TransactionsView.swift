import SwiftUI

// Transakce jednoho účtu (otevírá se tlačítkem Transakce v Detailu účtu).
// Nahoře hledání a filtr podle typu, transakce jsou seskupené po měsících, nejnovější
// nahoře. Klepnutí na transakci ji otevře k opravě, podržení nabídne Upravit a Smazat,
// kulaté tlačítko + vpravo dole přidá novou. Částky i součty měsíců jsou v korunách
// (kurzem ČNB ze dne obchodu). Export přibude v kroku 7.2.
struct TransactionsView: View {
    let portfolioId: Int

    @Environment(TransactionService.self) private var service
    @Environment(MarketDataService.self) private var marketData

    @State private var searchText = ""
    // Vybraný filtr typu, nil = Vše.
    @State private var typeFilter: TransactionType?
    @State private var isCreating = false
    @State private var editedTransaction: Transaction?
    @State private var transactionToDelete: Transaction?
    @State private var isShowingRefreshError = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle("Transakce")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Hledat v transakcích")
            // Kulaté tlačítko + jen nad seznamem. Prázdný stav má vlastní tlačítko Přidat transakci.
            .overlay(alignment: .bottomTrailing) {
                if service.hasLoaded && !service.transactions(inPortfolio: portfolioId).isEmpty {
                    addButton
                }
            }
            .sheet(isPresented: $isCreating) {
                // Typ nové transakce podle vybraného filtru (Vše = nákup).
                TransactionFormView(transaction: nil, asset: nil, portfolioId: portfolioId,
                                    type: typeFilter ?? .buy)
            }
            .sheet(item: $editedTransaction) { transaction in
                TransactionFormView(transaction: transaction, asset: service.asset(for: transaction),
                                    portfolioId: transaction.portfolioId)
            }
            .transactionDeleteConfirmation(for: $transactionToDelete)
            .alert("Transakce se nepodařilo obnovit", isPresented: $isShowingRefreshError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(service.loadError ?? "")
            }
            .task {
                if !service.hasLoaded {
                    await service.load()
                }
            }
            // Kurzy pro přepočet na koruny. Po přidání transakce v nové měně se načtou i její.
            // Detail účtu pod touto obrazovkou je skrytý a jeho načítání neběží.
            .task(id: service.transactions) {
                await marketData.load(for: service.transactions, assets: service.assets)
            }
    }

    // Načítání, chyba, žádné transakce, nebo seznam.
    @ViewBuilder private var content: some View {
        let all = service.transactions(inPortfolio: portfolioId)
        if !service.hasLoaded {
            if let loadError = service.loadError {
                ContentUnavailableView {
                    Label("Transakce se nepodařilo načíst", systemImage: "exclamationmark.triangle")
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
        } else if all.isEmpty {
            ContentUnavailableView {
                Label("Zatím žádné transakce", systemImage: "arrow.left.arrow.right")
            } description: {
                Text("Zapište první nákup. Z transakcí se pak spočítají pozice a zisk účtu.")
            } actions: {
                Button("Přidat transakci") {
                    isCreating = true
                }
                .buttonStyle(AppButtonStyle(.primary))
                .frame(maxWidth: 240)
            }
        } else {
            list(of: all)
        }
    }

    private func list(of all: [Transaction]) -> some View {
        let shown = Self.filtered(all, type: typeFilter, searchText: searchText, assets: service.assets)

        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                filterChips

                if shown.isEmpty {
                    if searchText.isEmpty {
                        ContentUnavailableView("Žádné \(typeFilter?.pluralTitle.lowercased() ?? "transakce")",
                                               systemImage: "line.3.horizontal.decrease.circle")
                    } else {
                        ContentUnavailableView.search(text: searchText)
                    }
                } else {
                    ForEach(Self.groupedByMonth(shown), id: \.month) { group in
                        VStack(alignment: .leading, spacing: 12) {
                            monthHeader(group.month, transactions: group.transactions)
                            monthCard(group.transactions)
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, 8)
            // Místo dole, aby poslední řádek nezakrylo tlačítko +.
            .padding(.bottom, 96)
        }
        .scrollDismissesKeyboard(.immediately)
        .refreshable {
            // Vlastní úloha (Task): SwiftUI obnovení stažením někdy přeruší a s ním by se
            // zrušil i rozběhnutý dotaz na server.
            await Task {
                await service.load()
                isShowingRefreshError = service.loadError != nil
            }.value
        }
    }

    // Filtr podle typu: Vše | Nákupy | Prodeje | Dividendy | Poplatky.
    private var filterChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Chip(title: "Vše", isSelected: typeFilter == nil) {
                    typeFilter = nil
                }
                ForEach(TransactionType.allCases, id: \.self) { type in
                    Chip(title: type.pluralTitle, isSelected: typeFilter == type) {
                        typeFilter = type
                    }
                }
            }
        }
    }

    // „Říjen 2026“ a vpravo součet měsíce v korunách („−10 864 Kč“), jako ve Figmě.
    private func monthHeader(_ month: Date, transactions: [Transaction]) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(DateOnly.monthTitle(month))
                .textStyle(.heading3)
                .foregroundStyle(Color(.textPrimary))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            if let total = monthTotal(transactions) {
                Text(total, format: .currency(code: "CZK").precision(.fractionLength(0))
                    .sign(strategy: .always(showZero: false)))
                    .textStyle(.descriptionBold)
                    .foregroundStyle(Color(.textSecondary))
                    .lineLimit(1)
            }
        }
    }

    // Částka transakce v korunách kurzem ČNB ze dne obchodu, nil = kurz chybí.
    private func czkAmount(of transaction: Transaction) -> Decimal? {
        marketData.converter.czk(transaction.amount, currency: transaction.currency, on: transaction.tradeDate)
    }

    // Součet měsíce v korunách, nebo nil, když u některé transakce kurz chybí
    // (neúplný součet by byl zavádějící).
    private func monthTotal(_ transactions: [Transaction]) -> Decimal? {
        var total: Decimal = 0
        for transaction in transactions {
            guard let czk = czkAmount(of: transaction) else { return nil }
            total += czk
        }
        return total
    }

    private func monthCard(_ transactions: [Transaction]) -> some View {
        Card(padding: 0, spacing: 0) {
            ForEach(transactions) { transaction in
                Button {
                    editedTransaction = transaction
                } label: {
                    TransactionRow(transaction: transaction, asset: service.asset(for: transaction),
                                   czkAmount: czkAmount(of: transaction))
                }
                .buttonStyle(PressableButtonStyle())
                .contextMenu {
                    Button("Upravit", systemImage: "pencil") {
                        editedTransaction = transaction
                    }
                    Button("Smazat", systemImage: "trash", role: .destructive) {
                        transactionToDelete = transaction
                    }
                }

                if transaction.id != transactions.last?.id {
                    RowDivider(leading: 72)
                }
            }
        }
    }

    // Kulaté tlačítko + vpravo dole, jako ve Figmě.
    private var addButton: some View {
        Button {
            isCreating = true
        } label: {
            Image(systemName: "plus")
                .iconFont(size: 24, weight: .semibold)
                .foregroundStyle(Color(.buttonOnPrimary))
                .frame(width: 64, height: 64)
                .background(Color(.buttonPrimary), in: Circle())
                .floatingShadow()
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("Přidat transakci")
        .padding(.trailing, 20)
        .padding(.bottom, 16)
    }

    // MARK: - Filtr a seskupení (statické, aby šly otestovat)

    // Transakce podle typu a hledaného textu. Hledá se v názvu a tickeru aktiva,
    // v názvu typu („dividenda“) a v poznámce, bez ohledu na velká písmena a diakritiku.
    static func filtered(_ transactions: [Transaction], type: TransactionType?, searchText: String,
                         assets: [Int: Asset]) -> [Transaction] {
        let text = searchText.trimmingCharacters(in: .whitespaces)
        return transactions.filter { transaction in
            if let type, transaction.type != type {
                return false
            }
            guard !text.isEmpty else { return true }
            let asset = transaction.assetId.flatMap { assets[$0] }
            let searchable = [asset?.name, asset?.symbol, transaction.type.title, transaction.note]
            return searchable.contains { $0?.localizedStandardContains(text) == true }
        }
    }

    // Seskupí transakce po měsících. Pořadí zůstane (nejnovější nahoře): každá transakce
    // se přidá k poslednímu měsíci, nebo začne nový. month je první den měsíce.
    static func groupedByMonth(_ transactions: [Transaction]) -> [(month: Date, transactions: [Transaction])] {
        var groups: [(month: Date, transactions: [Transaction])] = []
        for transaction in transactions {
            let components = DateOnly.calendar.dateComponents([.year, .month], from: transaction.tradeDate)
            let month = DateOnly.calendar.date(from: components) ?? transaction.tradeDate
            if let last = groups.last, last.month == month {
                groups[groups.count - 1].transactions.append(transaction)
            } else {
                groups.append((month: month, transactions: [transaction]))
            }
        }
        return groups
    }
}

#Preview {
    NavigationStack {
        TransactionsView(portfolioId: 1)
    }
    .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
    .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
    .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
