import SwiftUI

// Formulář Nová transakce / Upravit transakci podle Figmy. Pole se mění podle typu:
//   Nákup, Prodej  počet kusů, cena za kus, poplatek, datum
//   Dividenda      hrubá částka, sražená daň, datum
//   Poplatek       částka, datum, popis; aktivum je nepovinné
// U cizí měny je pod poli kurz ČNB ke dni obchodu a celková částka i v korunách.
struct TransactionFormView: View {
    // nil = nová transakce, jinak opravovaná transakce.
    let transaction: Transaction?

    @Environment(PortfolioService.self) private var portfolios
    @Environment(TransactionService.self) private var service
    @Environment(MarketDataService.self) private var marketData
    @Environment(\.dismiss) private var dismiss

    @State private var draft: TransactionDraft
    @State private var isPickingAsset = false
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var transactionToDelete: Transaction?
    @State private var isConfirmingDiscard = false
    // Kurz ČNB ke dni obchodu (u korun žádný). nil = zatím se nenačetl, nebo není.
    @State private var rate: ExchangeRate?
    // Kurz se hledal a nenašel (server ho nemá, nebo telefon není připojený).
    @State private var isRateMissing = false

    // Formulář, jak vypadal po otevření. Když se od něj rozepsaná transakce liší,
    // Zrušit se nejdřív zeptá, jestli změny zahodit.
    private let initialDraft: TransactionDraft

    // asset: aktivum opravované transakce (nebo předvybrané aktivum nové transakce),
    // portfolioId: předvybraný účet, type: předvybraný typ nové transakce
    // (ze seznamu filtrovaného třeba na Dividendy se rovnou přidává dividenda).
    init(transaction: Transaction?, asset: Asset?, portfolioId: Int?, type: TransactionType = .buy) {
        self.transaction = transaction
        var draft: TransactionDraft
        if let transaction {
            draft = TransactionDraft(transaction: transaction, asset: asset)
        } else {
            draft = TransactionDraft(portfolioId: portfolioId, asset: asset)
            draft.type = type
        }
        initialDraft = draft
        _draft = State(initialValue: draft)
    }

    // Změnil uživatel ve formuláři něco?
    private var hasChanges: Bool {
        draft != initialDraft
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

                    rateCard

                    if let total = draft.total {
                        totalCard(total)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            // Kurz se načte znovu po změně měny nebo data obchodu (.task(id:) předchozí
            // načítání zruší).
            .task(id: "\(draft.currency) \(DateOnly.string(from: draft.tradeDate))") {
                await loadRate()
            }
            // Lišta dole je vidět pořád, i když je formulář delší než obrazovka.
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 4) {
                    // Chyba je hned nad tlačítkem. Na konci formuláře by ji zakryla klávesnice.
                    if let errorMessage {
                        FormErrorText(errorMessage)
                            .padding(.bottom, 4)
                    }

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
                        if hasChanges {
                            isConfirmingDiscard = true
                        } else {
                            dismiss()
                        }
                    }
                    .disabled(isSaving)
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
            .discardChangesDialog(isPresented: $isConfirmingDiscard) {
                dismiss()
            }
        }
        // Rozepsaný formulář (a formulář během ukládání) nejde zavřít stažením dolů,
        // jen tlačítkem Zrušit, které se na zahození změn zeptá.
        .interactiveDismissDisabled(isSaving || hasChanges)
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
                numberField("Počet kusů", text: $draft.quantity, suffix: draft.asset?.quantityUnit ?? "ks")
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

    // MARK: - Kurz ČNB a částka v korunách

    // Kurz pro kartu, jen když patří k právě vybrané měně (po změně měny chvíli
    // zůstává ten starý, než se načte nový).
    private var currentRate: ExchangeRate? {
        guard let rate, rate.currency == CurrencyConverter.cnbCurrency(for: draft.currency) else { return nil }
        return rate
    }

    // „Kurz ČNB k 21. 10. 2026: 23,615 Kč/USD“ jako ve Figmě. U korun karta není.
    @ViewBuilder private var rateCard: some View {
        if draft.currency != "CZK" {
            if let rate = currentRate {
                RateInfoCard(title: "Kurz ČNB k \(DateOnly.formatted(rate.rateDate)): \(Self.rateText(rate))",
                             message: "Doplněno automaticky – potřebné pro výpočet zisku v korunách.")
            } else if isRateMissing {
                RateInfoCard(title: "Kurz ČNB k tomuto dni zatím nemáme",
                             message: "Transakci můžete uložit. Na koruny se přepočítá, až bude kurz k dispozici.")
            }
        }
    }

    // „23,615 Kč/USD“, u kurzu za 100 jednotek „15,234 Kč/100 JPY“. ČNB vyhlašuje
    // kurzy na tři desetinná místa.
    private static func rateText(_ rate: ExchangeRate) -> String {
        let value = rate.rate.formatted(.number.precision(.fractionLength(3)))
        let unit = rate.amount == 1 ? rate.currency : "\(rate.amount) \(rate.currency)"
        return "\(value) Kč/\(unit)"
    }

    private func loadRate() async {
        guard draft.currency != "CZK" else { return }
        isRateMissing = false
        let found = await marketData.rate(for: draft.currency, on: draft.tradeDate)
        // Uživatel mezitím změnil měnu nebo datum – výsledek už neplatí.
        guard !Task.isCancelled else { return }
        rate = found
        isRateMissing = found == nil
    }

    // Celkem v měně obchodu a pod tím v korunách, jako ve Figmě. U korun jen jeden řádek.
    private func totalCard(_ total: Decimal) -> some View {
        let title = draft.type == .dividend ? "Připsáno" : "Celkem"
        // Přepočet kurzem z karty (u GBX se počítá přes libry).
        let czk = currentRate.flatMap {
            CurrencyConverter(rates: [$0]).czk(total, currency: draft.currency, on: draft.tradeDate)
        }

        return Card {
            if draft.currency == "CZK" {
                totalRow(title, value: Text(total, format: .currency(code: "CZK")), isMain: true)
            } else {
                totalRow(title, value: Text(total, format: .currency(code: draft.currency)), isMain: czk == nil)
                if let czk {
                    totalRow("V korunách", value: Text(czk, format: .currency(code: "CZK").precision(.fractionLength(0))),
                             isMain: true)
                }
            }
        }
    }

    // Řádek karty Celkem. Hlavní částka (ta poslední) je větším písmem.
    private func totalRow(_ title: String, value: Text, isMain: Bool) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
            Spacer(minLength: 8)
            value
                .textStyle(isMain ? .heading2 : .textBold)
                .foregroundStyle(Color(.textPrimary))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .combine)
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

// Modrá karta s ikonou „i“: tučný nadpis a vysvětlení pod ním (kurz ČNB podle Figmy).
private struct RateInfoCard: View {
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "info.circle")
                .iconFont(size: 20, weight: .regular)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .textStyle(.descriptionBold)
                Text(message)
                    .textStyle(.descriptionRegular)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .foregroundStyle(Color(.textBrand))
        .padding(16)
        .background(Color(.bgBrandSoft), in: RoundedRectangle(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }
}

#Preview("Nová transakce") {
    TransactionFormView(transaction: nil, asset: SampleData.assets[0], portfolioId: 1)
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Dividenda · tmavý") {
    TransactionFormView(transaction: SampleData.transactions[2], asset: SampleData.assets[0], portfolioId: 1)
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
        .preferredColorScheme(.dark)
}
