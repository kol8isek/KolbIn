import SwiftUI

// Formulář Nová transakce / Upravit transakci podle Figmy. Pole se mění podle typu:
//   Nákup, Prodej  počet kusů, cena za kus, poplatek, datum
//   Dividenda      hrubá částka, sražená daň, datum
//   Poplatek       částka, datum, popis; aktivum je nepovinné
// Kurz ČNB a částku v korunách z Figmy doplní krok 3.1 (kurzy ČNB).
struct TransactionFormView: View {
    // nil = nová transakce, jinak opravovaná transakce.
    let transaction: Transaction?

    @Environment(PortfolioService.self) private var portfolios
    @Environment(TransactionService.self) private var service
    @Environment(\.dismiss) private var dismiss

    @State private var draft: TransactionDraft
    @State private var isPickingAsset = false
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var transactionToDelete: Transaction?

    // asset: aktivum opravované transakce (nebo předvybrané aktivum nové transakce),
    // portfolioId: předvybraný účet.
    init(transaction: Transaction?, asset: Asset?, portfolioId: Int?) {
        self.transaction = transaction
        if let transaction {
            _draft = State(initialValue: TransactionDraft(transaction: transaction, asset: asset))
        } else {
            _draft = State(initialValue: TransactionDraft(portfolioId: portfolioId, asset: asset))
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Picker("Typ transakce", selection: $draft.type) {
                        ForEach(TransactionType.allCases, id: \.self) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)

                    assetSection
                    portfolioField
                    amountFields
                    currencyField

                    if draft.type == .fee {
                        FormField(label: "Popis (nepovinný)", text: $draft.note, prompt: "Např. Konverze měny")
                    }

                    if let total = draft.total {
                        totalCard(total)
                    }

                    if let errorMessage {
                        FormErrorText(errorMessage)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            // Lišta dole je vidět pořád, i když je formulář delší než obrazovka.
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 4) {
                    Button {
                        save()
                    } label: {
                        if isSaving {
                            ProgressView()
                                .tint(Color(.buttonOnPrimary))
                        } else {
                            Text(transaction == nil ? "Uložit transakci" : "Uložit změny")
                        }
                    }
                    .buttonStyle(AppButtonStyle(.primary))
                    .disabled(isSaving)

                    // U opravy jde transakci smazat hned, bez posouvání formuláře.
                    if let transaction {
                        Button {
                            transactionToDelete = transaction
                        } label: {
                            Text("Smazat transakci")
                                .textStyle(.textBold)
                                .foregroundStyle(Color(.statusNegative))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(PressableButtonStyle())
                        .disabled(isSaving)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .background(Color(.bgCanvas))
            }
            .background(Color(.bgCanvas))
            .navigationTitle(transaction == nil ? "Nová transakce" : "Upravit transakci")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit") {
                        dismiss()
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Uložit") {
                        save()
                    }
                    .disabled(isSaving)
                }
            }
            .sheet(isPresented: $isPickingAsset) {
                AssetPickerView { asset in
                    select(asset)
                }
            }
            // Po smazání se formulář zavře.
            .transactionDeleteConfirmation(for: $transactionToDelete) {
                dismiss()
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    // MARK: - Aktivum

    private var assetSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(draft.type.requiresAsset ? "Aktivum" : "Aktivum (nepovinné)")
                .textStyle(.smallBold)
                .foregroundStyle(Color(.textSecondary))

            if let asset = draft.asset {
                Card {
                    HStack(spacing: 12) {
                        AssetLogo(ticker: asset.displaySymbol)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(asset.name)
                                .textStyle(.textBold)
                                .foregroundStyle(Color(.textPrimary))
                                .lineLimit(2)
                            Text([asset.displaySymbol, asset.isin].compactMap { $0 }.joined(separator: " · "))
                                .textStyle(.descriptionRegular)
                                .foregroundStyle(Color(.textSecondary))
                                .lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        Button("Změnit") {
                            isPickingAsset = true
                        }
                        .textStyle(.textBold)
                        .foregroundStyle(Color(.textBrand))
                    }
                    // Poplatek aktivum mít nemusí – jde ho odebrat.
                    if !draft.type.requiresAsset {
                        Button("Bez aktiva") {
                            draft.asset = nil
                        }
                        .textStyle(.descriptionBold)
                        .foregroundStyle(Color(.textBrand))
                    }
                }
            } else {
                Button {
                    isPickingAsset = true
                } label: {
                    DashedButtonLabel(title: "Vybrat aktivum", systemImage: "magnifyingglass")
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
    }

    // Vybrané aktivum z hledání. U nové transakce se převezme i jeho měna.
    private func select(_ asset: Asset) {
        draft.asset = asset
        if transaction == nil {
            draft.currency = asset.currency
        }
    }

    // MARK: - Účet

    private var portfolioField: some View {
        PickerField(label: "Účet", selection: $draft.portfolioId) {
            ForEach(portfolios.portfolios) { portfolio in
                Text(portfolioTitle(portfolio)).tag(Optional(portfolio.id))
            }
        } value: {
            if let portfolio = portfolios.portfolios.first(where: { $0.id == draft.portfolioId }) {
                HStack(spacing: 10) {
                    PortfolioLogo(portfolio: portfolio, broker: portfolios.broker(for: portfolio), size: 30)
                    Text(portfolioTitle(portfolio))
                        .lineLimit(1)
                }
            } else {
                Text("Vyberte účet")
            }
        }
    }

    // „XTB · Akcie a ETF“ – název účtu a jeho popis, jako ve Figmě.
    private func portfolioTitle(_ portfolio: Portfolio) -> String {
        [portfolio.name, portfolio.note].compactMap { $0 }.joined(separator: " · ")
    }

    // MARK: - Částky a datum

    @ViewBuilder private var amountFields: some View {
        switch draft.type {
        case .buy, .sell:
            HStack(alignment: .top, spacing: 12) {
                numberField("Počet kusů", text: $draft.quantity, suffix: quantityUnit)
                numberField("Cena za kus", text: $draft.price, suffix: draft.currency)
            }
            HStack(alignment: .top, spacing: 12) {
                numberField("Poplatek", text: $draft.fee, suffix: draft.currency, prompt: "0")
                dateField
            }
        case .dividend:
            HStack(alignment: .top, spacing: 12) {
                numberField("Částka (hrubá)", text: $draft.amount, suffix: draft.currency)
                numberField("Sražená daň", text: $draft.tax, suffix: draft.currency, prompt: "0")
            }
            dateField
        case .fee:
            HStack(alignment: .top, spacing: 12) {
                numberField("Částka", text: $draft.amount, suffix: draft.currency)
                dateField
            }
        }
    }

    // Číselné pole s klávesnicí s desetinnou čárkou.
    private func numberField(_ label: String, text: Binding<String>, suffix: String, prompt: String = "") -> some View {
        FormField(label: label, text: text, prompt: prompt, suffix: suffix)
            .keyboardType(.decimalPad)
    }

    // Jednotka počtu: u kryptoměny ticker („BTC“), jinak kusy.
    private var quantityUnit: String {
        guard let asset = draft.asset, asset.assetType == .crypto else { return "ks" }
        return asset.displaySymbol
    }

    // Datum obchodu. Výběr je v pevné zóně UTC stejně jako ukládání (viz DateOnly),
    // takže se den neposune. Budoucí dny vybrat nejde.
    private var dateField: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Datum obchodu")
                .textStyle(.smallBold)
                .foregroundStyle(Color(.textSecondary))
            DatePicker("Datum obchodu", selection: $draft.tradeDate, in: ...DateOnly.today,
                       displayedComponents: .date)
                .labelsHidden()
                .environment(\.timeZone, .gmt)
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
                .background(Color(.bgSurface), in: RoundedRectangle(cornerRadius: 16))
                .overlay {
                    RoundedRectangle(cornerRadius: 16)
                        .strokeBorder(Color(.borderSubtle), lineWidth: 1)
                }
        }
    }

    // MARK: - Měna a celkem

    // Měna obchodu – výchozí je měna aktiva, broker ale může obchod zaúčtovat v jiné.
    private var currencyField: some View {
        PickerField(label: "Měna obchodu", selection: $draft.currency) {
            ForEach(currencyOptions, id: \.self) { code in
                Text(code).tag(code)
            }
        } value: {
            Text(draft.currency)
        }
    }

    // Nabízené měny bez opakování: měna aktiva, měny účtů a právě vybraná.
    private var currencyOptions: [String] {
        var options: [String] = []
        for code in [draft.asset?.currency, draft.currency].compactMap({ $0 }) + Portfolio.currencies
        where !options.contains(code) {
            options.append(code)
        }
        return options
    }

    private func totalCard(_ total: Decimal) -> some View {
        Card {
            HStack {
                Text(draft.type == .dividend ? "Připsáno" : "Celkem")
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
                Spacer()
                Text(total, format: .currency(code: draft.currency))
                    .textStyle(.heading3)
                    .foregroundStyle(Color(.textPrimary))
            }
        }
    }

    // MARK: - Uložení

    private func save() {
        let input: TransactionInput
        do {
            input = try draft.validated()
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        errorMessage = nil
        isSaving = true
        Task {
            do {
                if let transaction {
                    try await service.update(transaction, with: input, asset: draft.asset)
                } else {
                    try await service.create(input, asset: draft.asset)
                }
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

#Preview("Nová transakce") {
    TransactionFormView(transaction: nil, asset: SampleData.assets[0], portfolioId: 1)
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Dividenda · tmavý") {
    TransactionFormView(transaction: SampleData.transactions[2], asset: SampleData.assets[0], portfolioId: 1)
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
        .preferredColorScheme(.dark)
}
