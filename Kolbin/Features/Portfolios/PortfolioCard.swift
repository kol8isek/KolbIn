import SwiftUI

// Karta účtu v seznamu Portfolia podle Figmy: logo brokera, název a popisek
// (popis · měna · od data), pod tím hodnota účtu v korunách se ziskem v procentech
// a počet pozic. Graf hodnoty přibude v kroku 4.x, import výpisu v kroku 7.3.
struct PortfolioCard: View {
    let portfolio: Portfolio
    let broker: Broker?
    // Souhrn účtu z transakcí. nil = transakce se ještě načítají, nebo účet žádné nemá.
    var summary: PortfolioSummary? = nil
    // Ceny a kurzy se teprve načítají a hodnota by byla neúplná – místo ní kolečko.
    var isWaiting = false

    var body: some View {
        Card(padding: 20) {
            HStack(spacing: 12) {
                PortfolioLogo(portfolio: portfolio, broker: broker)

                VStack(alignment: .leading, spacing: 2) {
                    Text(portfolio.name)
                        .textStyle(.heading3)
                        .foregroundStyle(Color(.textPrimary))
                    Text(subtitle)
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
                .lineLimit(1)

                Spacer(minLength: 8)

                Image(systemName: "chevron.right")
                    .iconFont(size: 14, weight: .semibold)
                    .foregroundStyle(Color(.textTertiary))
                    .accessibilityHidden(true)
            }

            if isWaiting {
                ProgressView()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if let summary {
                // „612 340 Kč  ▲ 14,2 %“
                HStack(spacing: 10) {
                    Text(summary.value, format: .currency(code: "CZK").precision(.fractionLength(0)))
                        .textStyle(.heading2)
                        .foregroundStyle(Color(.textPrimary))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    if let percent = summary.unrealizedPercent {
                        ProfitPercentBadge(percent: percent)
                    }
                }

                // „9 pozic · zadáno ručně“ – transakce zatím jdou jen zapsat ručně.
                Label(positionsText(summary.heldPositionCount) + " · zadáno ručně", systemImage: "pencil")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
            }
        }
        // VoiceOver přečte kartu jako jeden celek: název, popisek a hodnotu.
        .accessibilityElement(children: .combine)
    }

    // „1 pozice“, „3 pozice“, „9 pozic“.
    private func positionsText(_ count: Int) -> String {
        "\(count.formatted()) \(czechPlural(count, one: "pozice", few: "pozice", many: "pozic"))"
    }

    // Datum se formátuje podle nastavení telefonu, česky „3. 2. 2022“.
    private var subtitle: String {
        let date = portfolio.createdAt.formatted(date: .numeric, time: .omitted)
        return (portfolio.detailParts(broker: broker) + ["od \(date)"]).joined(separator: " · ")
    }
}

// Zisk od nákupu v procentech: zelený štítek s trojúhelníkem nahoru („▲ 14,2 %“),
// při ztrátě červený s trojúhelníkem dolů. Směr ukazuje trojúhelník, číslo je bez znaménka.
struct ProfitPercentBadge: View {
    let percent: Decimal   // podíl: 0,142 znamená 14,2 %

    var body: some View {
        let isLoss = percent < 0
        Badge(abs(percent).formatted(.percent.precision(.fractionLength(1))),
              kind: isLoss ? .negative : .positive,
              icon: isLoss ? "arrowtriangle.down.fill" : "triangle.fill")
            // VoiceOver trojúhelník nevidí, dostane proto číslo se znaménkem.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("Zisk od nákupu \(percent.formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())))"))
    }
}

// Logo účtu: zkratka brokera v kolečku. Účet bez brokera ze seznamu má zkratku
// ze svého názvu.
struct PortfolioLogo: View {
    let portfolio: Portfolio
    let broker: Broker?
    var size: CGFloat = 44

    var body: some View {
        AssetLogo(ticker: logoAbbreviation(for: broker?.name ?? portfolio.name), size: size)
    }
}

#Preview {
    let summaries = PositionCalculator.summaries(
        transactions: SampleData.transactions,
        assets: Dictionary(uniqueKeysWithValues: SampleData.assets.map { ($0.id, $0) }),
        prices: Dictionary(uniqueKeysWithValues: SampleData.prices.map { ($0.assetId, $0) }),
        converter: CurrencyConverter(rates: SampleData.rates))
    return VStack(spacing: 16) {
        ForEach(SampleData.portfolios) { portfolio in
            PortfolioCard(portfolio: portfolio,
                          broker: SampleData.brokers.first { $0.id == portfolio.brokerId },
                          summary: summaries[portfolio.id])
        }
    }
    .padding()
    .background(Color(.bgCanvas))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
