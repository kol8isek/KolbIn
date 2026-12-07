import SwiftUI

// Nové upozornění podle Figmy (otevírá se z Detailu aktiva a z části Upozornění ve
// Sledovaných): aktivum s aktuální cenou, přepínač „Cena vzroste nad | Cena klesne pod“,
// cílová cena s grafem za poslední měsíc a rychlé volby +2 %, +5 %, +10 % a Vlastní.
//
// Cílová cena je v korunách, u aktiva v cizí měně jde přepnout na jeho měnu (např. USD).
// Přepínače „Upozornit i při zavřené aplikaci“ a „Po splnění vypnout“ z Figmy tu nejsou:
// obojí platí vždy (požadavek 10), proto je místo nich jen vysvětlující text.
struct PriceAlertFormView: View {
    let asset: Asset

    @Environment(PriceAlertService.self) private var service
    @Environment(MarketDataService.self) private var marketData
    @Environment(TransactionService.self) private var transactionService
    @Environment(WatchlistService.self) private var watchlistService
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    // Velikost textu nastavená v telefonu (Dynamic Type).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var direction: AlertDirection = .above
    // Měna cílové ceny: „CZK“, nebo měna aktiva.
    @State private var currency = "CZK"
    @State private var choice: TargetChoice = .preset(5)
    // Text pole Vlastní cílová cena.
    @State private var customText = ""
    // Ceny aktiva za poslední měsíc (graf, aktuální cena, změna za den).
    @State private var prices = AssetPrices()
    @State private var isLoading = false
    @State private var loadError: String?
    @State private var errorMessage: String?
    @State private var isSaving = false

    // Jak je cílová cena zadaná: rychlou volbou (procenta od aktuální ceny), nebo ručně.
    enum TargetChoice: Hashable {
        case preset(Decimal)
        case custom
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    assetCard
                    SegmentedPicker(selection: $direction)
                    targetCard
                    if let loadError {
                        FormErrorText(loadError)
                    }
                    PriceAlertInfoBanner()
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.top, 8)
                .padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    // Chyba je hned nad tlačítkem, aby ji nezakryla klávesnice.
                    if let errorMessage {
                        FormErrorText(errorMessage)
                    }
                    Button {
                        save()
                    } label: {
                        if isSaving {
                            ProgressView()
                                .tint(Color(.buttonOnPrimary))
                        } else {
                            Text("Vytvořit upozornění")
                        }
                    }
                    .buttonStyle(AppButtonStyle(.primary))
                    .disabled(isSaving || currentPrice == nil)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 8)
                .background(Color(.bgCanvas))
            }
            .background(Color(.bgCanvas))
            .navigationTitle("Nové upozornění")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit") {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
            }
            .task {
                await load()
            }
            // Jiná měna: ručně zadaná cena by v ní nedávala smysl, začne se znovu od +5 %.
            .onChange(of: currency) {
                if choice == .custom {
                    choice = .preset(5)
                }
                errorMessage = nil
            }
            .onChange(of: direction) {
                errorMessage = nil
            }
        }
        .interactiveDismissDisabled(isSaving)
    }

    // MARK: - Ceny

    // Aktuální cena v měně cíle (poslední cena, u korun přepočtená kurzem ČNB).
    private var currentPrice: Decimal? {
        guard let latest = prices.latest else { return nil }
        return PriceAlertCheck.price(of: latest, assetCurrency: asset.currency, in: currency,
                                     converter: prices.converter)
    }

    // Cílová cena podle rychlé volby, nebo z pole Vlastní (nil = text není číslo).
    private var target: Decimal? {
        switch choice {
        case .preset(let percent):
            return currentPrice.map { PriceAlertCheck.presetTarget(price: $0, percent: percent, direction: direction) }
        case .custom:
            return DecimalInput.parse(customText)
        }
    }

    // Body grafu v měně cíle: v korunách přepočtené kurzem z každého dne, jinak ceny aktiva.
    private var chartPoints: [ValuePoint] {
        if currency == "CZK" {
            return AssetChart.points(prices: prices.history, currency: asset.currency, converter: prices.converter)
        }
        return prices.history.map { ValuePoint(date: $0.priceDate, value: $0.closePrice) }
    }

    // Načte ceny za poslední měsíc: nejdřív z telefonu, co chybí, doplní server.
    // Data aktiv, která uživatel drží, sleduje nebo má s upozorněním, se ukládají
    // do telefonu, ostatních jen do paměti (stejně jako v Detailu aktiva).
    private func load() async {
        let from = AssetChart.startDate(for: .month, today: DateOnly.today)
        let isTracked = transactionService.transactions.contains { $0.assetId == asset.id }
            || watchlistService.isWatched(asset.id)
            || service.trackedAssetIds?.contains(asset.id) == true
        let cached = marketData.cachedAssetPrices(for: asset, from: from, isTracked: isTracked)
        if cached.latest != nil {
            prices = cached
        }
        isLoading = true
        defer { isLoading = false }
        do {
            prices = try await marketData.loadAssetPrices(for: asset, from: from, isTracked: isTracked)
            loadError = nil
        } catch where error.isCancellation || Task.isCancelled {
            // Zavřené okno není chyba.
        } catch {
            loadError = error is URLError
                ? "Nejste připojeni k internetu. Ukazujeme naposledy uložené ceny."
                : "Ceny se nepodařilo načíst. Zkuste to prosím znovu."
        }
    }

    // MARK: - Aktivum

    // Logo, název, aktuální cena a změna za den.
    private var assetCard: some View {
        Card {
            HStack(spacing: 12) {
                AssetLogo(ticker: asset.displaySymbol)
                VStack(alignment: .leading, spacing: 2) {
                    Text(asset.name)
                        .textStyle(.heading3)
                        .foregroundStyle(Color(.textPrimary))
                        .lineLimit(2)
                    if let currentPrice {
                        Text("Aktuální cena \(PriceAlertCheck.priceText(currentPrice, currency: currency, locale: locale))")
                            .textStyle(.descriptionRegular)
                            .foregroundStyle(Color(.textSecondary))
                    } else if isLoading {
                        ProgressView()
                    } else {
                        Text("Cenu tohoto aktiva zatím nemáme.")
                            .textStyle(.descriptionRegular)
                            .foregroundStyle(Color(.textSecondary))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                dailyChangeBadge
            }
        }
    }

    // „+3,2 % dnes“ – změna proti předchozímu obchodnímu dni.
    @ViewBuilder private var dailyChangeBadge: some View {
        if let latest = prices.latest,
           let change = AssetChart.dailyChange(latest: latest, history: prices.history,
                                               currency: asset.currency, converter: prices.converter) {
            let percent = change.percent.formatted(.percent.precision(.fractionLength(1))
                .sign(strategy: .always(includingZero: false)).locale(locale))
            let day = latest.priceDate == DateOnly.today ? "dnes" : "za \(DateOnly.dayAndMonth(latest.priceDate, locale: locale))"
            Badge("\(percent) \(day)", kind: change.percent > 0 ? .positive : (change.percent < 0 ? .negative : .neutral))
                .fixedSize()
        }
    }

    // MARK: - Cílová cena

    // „Cílová cena“, velké číslo, rozdíl od aktuální ceny, graf a rychlé volby.
    private var targetCard: some View {
        Card(spacing: 12) {
            VStack(spacing: 8) {
                Text("Cílová cena")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
                Text(target.map { PriceAlertCheck.priceText($0, currency: currency, locale: locale) } ?? "–")
                    .textStyle(.numberHero)
                    .monospacedDigit()
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                differenceBadge
            }
            .frame(maxWidth: .infinity)

            if chartPoints.count >= 2 {
                PriceAlertChart(points: chartPoints, target: target, direction: direction)
                    .frame(height: 140)
            }

            presetChips

            if choice == .custom {
                FormField(label: "Vlastní cílová cena", text: $customText,
                          prompt: currentPrice.map { "Např. \(DecimalInput.text($0, locale: locale))" } ?? "",
                          suffix: currency == "CZK" ? "Kč" : currency)
                    .keyboardType(.decimalPad)
            }

            if asset.currency != "CZK" {
                currencyPicker
            }
        }
    }

    // „+3,6 % od aktuální ceny“ – zelený nad cenou, červený pod ní.
    @ViewBuilder private var differenceBadge: some View {
        if let target, let currentPrice, currentPrice > 0 {
            let difference = PriceAlertCheck.difference(target: target, price: currentPrice)
            let text = difference.formatted(.percent.precision(.fractionLength(1))
                .sign(strategy: .always(includingZero: false)).locale(locale))
            Badge("\(text) od aktuální ceny",
                  kind: difference > 0 ? .positive : (difference < 0 ? .negative : .neutral))
        }
    }

    // Rychlé volby: „+2 %“, „+5 %“, „+10 %“ (u „pod“ se znaménkem minus) a „Vlastní“.
    // Mřížka se čtyřmi stejně širokými sloupci; při největším písmu by se čipy zkrátily
    // na „+…“, proto jsou po dvou ve dvou řádcích.
    private var presetChips: some View {
        let columnCount = dynamicTypeSize.isAccessibilitySize ? 2 : 4
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columnCount),
                         spacing: 8) {
            ForEach(PriceAlertCheck.presetPercents, id: \.self) { percent in
                Chip(title: presetTitle(percent), isSelected: choice == .preset(percent), fillsWidth: true) {
                    choice = .preset(percent)
                    errorMessage = nil
                }
            }
            Chip(title: "Vlastní", isSelected: choice == .custom, fillsWidth: true) {
                // Pole se předvyplní dosavadní cílovou cenou, uživatel ji jen upraví.
                if choice != .custom, let target {
                    customText = DecimalInput.text(target, locale: locale)
                }
                choice = .custom
                errorMessage = nil
            }
        }
    }

    // „+5 %“ nebo „−5 %“ podle směru.
    private func presetTitle(_ percent: Decimal) -> String {
        let signed = direction == .above ? percent : -percent
        return (signed / 100).formatted(.percent.precision(.fractionLength(0)).sign(strategy: .always())
            .locale(locale))
    }

    // Měna cílové ceny u aktiva v cizí měně: koruny, nebo měna aktiva.
    private var currencyPicker: some View {
        HStack {
            Text("Měna cílové ceny")
                .textStyle(.descriptionRegular)
                .foregroundStyle(Color(.textSecondary))
            Spacer(minLength: 12)
            Picker("Měna cílové ceny", selection: $currency) {
                Text("Kč").tag("CZK")
                Text(asset.currency).tag(asset.currency)
            }
            .pickerStyle(.segmented)
            .fixedSize()
        }
    }

    // MARK: - Uložení

    private func save() {
        if let error = PriceAlertCheck.validationError(target: target, price: currentPrice, direction: direction) {
            errorMessage = error
            return
        }
        guard let target else { return }
        let input = PriceAlertInput(assetId: asset.id, targetPrice: target, currency: currency, direction: direction)
        errorMessage = nil
        isSaving = true
        Task {
            // Poprvé se iOS zeptá, jestli smí aplikace posílat notifikace. Upozornění
            // se uloží i bez povolení – splněné se pak ukáže aspoň ve Sledovaných.
            _ = await AlertNotifications.requestPermission()
            await service.refreshNotificationStatus()
            do {
                try await service.create(input, asset: asset)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
                isSaving = false
            }
        }
    }
}

#Preview("Nové upozornění") {
    PriceAlertFormView(asset: SampleData.assets[0])
        .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
        .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates,
                                       history: SampleData.priceHistory))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Bitcoin · tmavý") {
    PriceAlertFormView(asset: SampleData.assets[3])
        .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
        .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates,
                                       history: SampleData.priceHistory))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
        .preferredColorScheme(.dark)
}
