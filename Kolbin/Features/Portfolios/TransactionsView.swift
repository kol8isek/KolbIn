import SwiftUI

// Transakce jednoho účtu (otevírá se tlačítkem Transakce v Detailu účtu).
// Nahoře hledání a filtr podle typu, transakce jsou seskupené po měsících, nejnovější
// nahoře. Klepnutí na transakci ji otevře k opravě, podržení nabídne Upravit a Smazat,
// kulaté tlačítko + vpravo dole přidá novou.
// Součty měsíců v korunách z Figmy přibudou s kurzy ČNB (krok 3.1), export v kroku 7.2.
struct TransactionsView: View {
    let portfolioId: Int

    @Environment(TransactionService.self) private var service

    @State private var searchText = ""
    // Vybraný filtr typu, nil = Vše.
    @State private var typeFilter: TransactionType?
    @State private var isCreating = false
    @State private var editedTransaction: Transaction?
    @State private var transactionToDelete: Transaction?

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
            .task {
                if !service.hasLoaded {
                    await service.load()
                }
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
                            Text(DateOnly.monthTitle(group.month))
                                .textStyle(.heading3)
                                .foregroundStyle(Color(.textPrimary))
                                .accessibilityAddTraits(.isHeader)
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
            await service.load()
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

    private func monthCard(_ transactions: [Transaction]) -> some View {
        Card(padding: 0, spacing: 0) {
            ForEach(transactions) { transaction in
                Button {
                    editedTransaction = transaction
                } label: {
                    TransactionRow(transaction: transaction, asset: service.asset(for: transaction))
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
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
