import SwiftUI

// Složení portfolia podle Figmy: z čeho se skládá hodnota všech účtů. Čipy nahoře
// přepínají dělení koláčového grafu (Podle typu | Aktiva | Měny | Účty), pod grafem je
// karta Podle měny a pět největších pozic. Otevírá se z Přehledu (Detail) a z Portfolií
// (čip Složení). Tlačítko ⓘ vysvětlí, jak se podíly počítají. Počítá se z pozic všech
// účtů (PositionCalculator) a dělí ve PortfolioComposition.
struct PortfolioCompositionView: View {
    @Environment(PortfolioService.self) private var portfolioService
    @Environment(TransactionService.self) private var transactionService
    @Environment(MarketDataService.self) private var marketData

    @State private var grouping: CompositionGrouping = .type
    @State private var isShowingInfo = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle("Složení portfolia")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        isShowingInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                    }
                    .accessibilityLabel("Jak se složení počítá")
                }
            }
            .alert("Jak se složení počítá", isPresented: $isShowingInfo) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Podíly vycházejí z hodnoty pozic ve všech účtech: počet kusů × poslední denní cena, "
                     + "přepočtená na koruny kurzem ČNB. Měna je ta, ve které se aktivum obchoduje. "
                     + "Když je skupin víc než čtyři, menší se sečtou do Ostatní. "
                     + "Pozice, ke kterým chybí cena nebo kurz, se nezapočítají.")
            }
    }

    // Načítání, prázdné složení, nebo karty se složením.
    @ViewBuilder private var content: some View {
        // Souhrn každého účtu, stejně jako na Portfoliích a na Přehledu.
        let summaries = PositionCalculator.summaries(transactions: transactionService.transactions,
                                                     assets: transactionService.assets,
                                                     prices: marketData.prices,
                                                     converter: marketData.converter)
        let portfolios = portfolioService.portfolios
        let slices = PortfolioComposition.slices(by: grouping, summaries: summaries, portfolios: portfolios)
        // Pozice, které se drží, ale chybí jim cena nebo kurz – ve složení nejsou.
        let hasUnvalued = summaries.values.contains { summary in
            summary.positions.contains { $0.quantity > 0 && $0.value == nil }
        }

        if !transactionService.hasLoaded || !portfolioService.hasLoaded || (marketData.isLoading && hasUnvalued) {
            // Při prvním načítání by složení bylo jen částečné.
            ProgressView()
        } else if slices.isEmpty {
            ContentUnavailableView {
                Label("Zatím není co ukázat", systemImage: "chart.pie")
            } description: {
                Text(hasUnvalued
                     ? "Aktivům v účtech zatím chybí ceny. Složení se ukáže, až se ceny načtou."
                     : "Složení se ukáže, až budete mít v účtech aktiva.")
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: Spacing.sectionSpacing) {
                    groupingChips

                    chartCard(slices: slices, summaries: summaries, portfolios: portfolios)

                    if let notice = incompleteNotice(hasUnvalued: hasUnvalued) {
                        Label(notice, systemImage: "exclamationmark.triangle.fill")
                            .textStyle(.descriptionRegular)
                            .foregroundStyle(Color(.textSecondary))
                    }

                    currencyCard(PortfolioComposition.slices(by: .currency, summaries: summaries,
                                                             portfolios: portfolios))

                    largestPositionsCard(PortfolioComposition.largestPositions(summaries: summaries,
                                                                               portfolios: portfolios))

                    if let rateDate = PortfolioComposition.rateDate(summaries: summaries,
                                                                    converter: marketData.converter) {
                        Text("Hodnoty jsou přepočtené kurzem ČNB k \(DateOnly.formatted(rateDate)).")
                            .textStyle(.smallRegular)
                            .foregroundStyle(Color(.textTertiary))
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
        }
    }

    // Čipy Podle typu | Aktiva | Měny | Účty. Při velkém písmu se dají posunout do strany.
    private var groupingChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(CompositionGrouping.allCases, id: \.self) { option in
                    Chip(title: option.title, isSelected: grouping == option) {
                        withAnimation(.snappy) {
                            grouping = option
                        }
                    }
                }
            }
        }
    }

    // MARK: - Graf

    // Karta s koláčovým grafem: uprostřed celková hodnota a počet aktiv, pod grafem
    // legenda s hodnotou a podílem každého dílu.
    private func chartCard(slices: [CompositionSlice], summaries: [Int: PortfolioSummary],
                           portfolios: [Portfolio]) -> some View {
        let total = slices.reduce(0) { $0 + $1.value }
        // Počet aktiv ve složení – každé aktivum jednou, i když je ve více účtech.
        let assetCount = PortfolioComposition.groups(by: .asset, summaries: summaries, portfolios: portfolios).count

        return Card {
            VStack(spacing: 18) {
                CompositionDonut(slices: slices, size: 220, ringWidth: 31) {
                    VStack(spacing: 2) {
                        Text(total, format: .currency(code: "CZK").precision(.fractionLength(0)))
                            .textStyle(.heading3)
                            .foregroundStyle(Color(.textPrimary))
                        Text("celkem · \(assetCount.formatted()) "
                             + czechPlural(assetCount, one: "aktivum", few: "aktiva", many: "aktiv"))
                            .textStyle(.smallRegular)
                            .foregroundStyle(Color(.textSecondary))
                    }
                    .accessibilityElement(children: .combine)
                }

                VStack(spacing: 13) {
                    ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                        legendRow(slice, color: compositionColor(at: index))
                        if index < slices.count - 1 {
                            RowDivider(leading: 0)
                        }
                    }
                }
            }
            // Figma má nad grafem a pod legendou 24 bodů, karta sama dává 16.
            .padding(.vertical, 8)
        }
    }

    // Řádek legendy: barevná čárka, název, hodnota v korunách a vpravo podíl.
    private func legendRow(_ slice: CompositionSlice, color: Color) -> some View {
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(color)
                .frame(width: 4, height: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(slice.title)
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
                Text(slice.value, format: .currency(code: "CZK").precision(.fractionLength(0)))
                    .textStyle(.smallRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
            Spacer(minLength: 8)
            Text(slice.share, format: compositionPercentFormat(slice.share))
                .textStyle(.heading3)
                .foregroundStyle(Color(.textPrimary))
        }
        // VoiceOver přečte řádek najednou: „Akcie, 724 147 Kč, 58 %“.
        .accessibilityElement(children: .combine)
    }

    // MARK: - Podle měny

    // Skládaný pruh s podílem každé měny a pod ním legenda („USD 62 %“).
    private func currencyCard(_ slices: [CompositionSlice]) -> some View {
        Card {
            Text("Podle měny")
                .textStyle(.heading3)
                .foregroundStyle(Color(.textPrimary))
                .accessibilityAddTraits(.isHeader)

            // GeometryReader zjistí šířku karty; každý díl pruhu má šířku podle podílu
            // (mezi díly jsou mezery 3 body).
            GeometryReader { geometry in
                let gaps = CGFloat(slices.count - 1) * 3
                HStack(spacing: 3) {
                    ForEach(Array(slices.enumerated()), id: \.element.id) { index, slice in
                        Capsule()
                            .fill(compositionColor(at: index))
                            .frame(width: max(0, (geometry.size.width - gaps) * double(slice.share)))
                    }
                }
            }
            .frame(height: 12)
            .accessibilityHidden(true)

            // Legenda vedle sebe jako ve Figmě. Když se nevejde (čtyři měny), je ve dvou
            // sloupcích po dvou dílech, a při velkém písmu pod sebou. ViewThatFits
            // použije první uspořádání, které se do šířky karty vejde.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) {
                    currencyLegend(slices, slices.indices)
                }
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 8) {
                    GridRow {
                        currencyLegend(slices, slices.indices.prefix(2))
                    }
                    GridRow {
                        currencyLegend(slices, slices.indices.dropFirst(2))
                    }
                }
                VStack(alignment: .leading, spacing: 8) {
                    currencyLegend(slices, slices.indices)
                }
            }
        }
    }

    // Položky legendy měn pro vybraná pořadí dílů (pořadí určuje barvu).
    private func currencyLegend(_ slices: [CompositionSlice], _ indices: Range<Int>) -> some View {
        ForEach(indices, id: \.self) { index in
            let slice = slices[index]
            HStack(spacing: 6) {
                Circle()
                    .fill(compositionColor(at: index))
                    .frame(width: 8, height: 8)
                Text("\(slice.title) \(slice.share, format: compositionPercentFormat(slice.share))")
                    .textStyle(.smallBold)
                    .foregroundStyle(Color(.textSecondary))
                    .lineLimit(1)
            }
            .fixedSize()
        }
    }

    // MARK: - Největší pozice

    // Pět nejcennějších aktiv s podílem a pruhem. Nejdelší pruh má největší pozice,
    // ostatní jsou kratší v poměru k ní.
    private func largestPositionsCard(_ positions: [CompositionSlice]) -> some View {
        let largestShare = positions.first?.share ?? 1

        return Card(spacing: 16) {
            Text("Největší pozice")
                .textStyle(.heading3)
                .foregroundStyle(Color(.textPrimary))
                .accessibilityAddTraits(.isHeader)

            ForEach(positions) { position in
                VStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(position.title)
                            .textStyle(.descriptionRegular)
                            .foregroundStyle(Color(.textPrimary))
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Text(position.share, format: .percent.precision(.fractionLength(1)))
                            .textStyle(.descriptionBold)
                            .foregroundStyle(Color(.textPrimary))
                    }
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color(.bgSurface2))
                            Capsule()
                                .fill(Color(.chart1))
                                .frame(width: geometry.size.width * double(position.share / largestShare))
                        }
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    // MARK: - Pomocné funkce

    // Upozornění pod grafem, když složení není úplné, jinak nil.
    private func incompleteNotice(hasUnvalued: Bool) -> String? {
        if let loadError = marketData.loadError {
            return loadError
        }
        if hasUnvalued {
            return "Některým aktivům chybí cena nebo kurz, ve složení nejsou."
        }
        return nil
    }

    // Podíl pro šířku pruhu (SwiftUI počítá rozměry v CGFloat, ne v Decimal).
    private func double(_ value: Decimal) -> CGFloat {
        CGFloat(NSDecimalNumber(decimal: value).doubleValue)
    }
}

#Preview("Složení") {
    NavigationStack {
        PortfolioCompositionView()
    }
    .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
    .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
    .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Složení · tmavý") {
    NavigationStack {
        PortfolioCompositionView()
    }
    .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
    .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
    .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
    .preferredColorScheme(.dark)
}
