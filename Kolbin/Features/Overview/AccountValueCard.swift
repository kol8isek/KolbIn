import Charts
import SwiftUI

// Karta účtu v sekci Moje účty na Přehledu podle Figmy: logo a název účtu, hodnota,
// malý graf hodnoty za poslední rok a zisk za rok v procentech.
struct AccountValueCard: View {
    let portfolio: Portfolio
    let broker: Broker?
    let value: Decimal?          // hodnota dnes v Kč; nil = účet zatím nemá transakce
    let points: [ValuePoint]     // hodnota po týdnech za poslední rok (malý graf)
    let yearPercent: Decimal?    // zisk za rok jako podíl (0,142 = 14,2 %)
    // Ceny a kurzy se teprve načítají – místo hodnoty kolečko.
    var isWaiting = false

    // Velikost textu nastavená v telefonu (Dynamic Type).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Šířka karty podle Figmy; karty se posouvají do strany. Při největším písmu
    // (pro zrakově postižené) je karta širší, aby se do ní vešel název i čísla.
    private var width: CGFloat {
        dynamicTypeSize.isAccessibilitySize ? 260 : 168
    }

    var body: some View {
        Card(padding: 16, spacing: 10) {
            HStack(spacing: 8) {
                PortfolioLogo(portfolio: portfolio, broker: broker, size: 28)
                Text(portfolio.name)
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
            }

            if isWaiting {
                ProgressView()
                    .frame(height: 24)
            } else {
                Text(value ?? 0, format: .currency(code: "CZK").precision(.fractionLength(0)))
                    .textStyle(.heading3)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }

            sparkline
                .frame(height: 32)

            if isWaiting {
                Color.clear
                    .frame(height: 20)
            } else if let yearPercent {
                // „↗ 14,2 % za rok“ – celé v barvě změny.
                HStack(spacing: 4) {
                    ChangeLabel(change: yearPercent)
                    Text("za rok")
                        .textStyle(.descriptionBold)
                        .foregroundStyle(ChangeLabel.color(for: yearPercent))
                }
                .lineLimit(1)
            } else {
                // Zisk za rok není z čeho spočítat (účet bez nákupů).
                Text(value == nil ? "Zatím bez transakcí" : "Bez nákupů za rok")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
                    .lineLimit(1)
            }
        }
        .frame(width: width)
        // VoiceOver přečte kartu jako jeden celek: název, hodnotu a zisk.
        .accessibilityElement(children: .combine)
    }

    // Malý graf hodnoty účtu (Swift Charts). Týdny před prvním nákupem, kdy byla hodnota
    // nula, se vynechají, jinak by čára začínala skokem od nuly.
    @ViewBuilder private var sparkline: some View {
        let shown = Array(points.drop { $0.value == 0 })
        if shown.count >= 2, let first = shown.first?.value, let last = shown.last?.value {
            let color = last >= first ? Color(.statusPositive) : Color(.statusNegative)
            Chart(shown, id: \.date) { point in
                // Graf potřebuje Double; jde jen o výšku čáry, s penězi se tu nepočítá.
                LineMark(x: .value("Den", point.date),
                         y: .value("Hodnota", NSDecimalNumber(decimal: point.value).doubleValue))
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(color)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            // Osa Y od nejnižší hodnoty, ne od nuly – jinak by čára byla skoro rovná.
            .chartYScale(domain: .automatic(includesZero: false))
            .accessibilityHidden(true)
        } else {
            Color.clear
        }
    }
}

#Preview {
    let assets = Dictionary(uniqueKeysWithValues: SampleData.assets.map { ($0.id, $0) })
    let latest = Dictionary(uniqueKeysWithValues: SampleData.prices.map { ($0.assetId, $0) })
    let history = Dictionary(grouping: (SampleData.priceHistory + SampleData.prices)
        .sorted { $0.priceDate < $1.priceDate }, by: \.assetId)
    let today = DateOnly.today
    let portfolio = SampleData.portfolios[0]
    let performance = PortfolioHistory.performance(
        start: PortfolioHistory.startDate(for: .year, firstTrade: today, today: today),
        columns: PortfolioHistory.yearWeeks(today: today),
        transactions: SampleData.transactions.filter { $0.portfolioId == portfolio.id },
        assets: assets, latest: latest, history: history, converter: CurrencyConverter(rates: SampleData.rates))
    return AccountValueCard(portfolio: portfolio, broker: SampleData.brokers[0],
                            value: performance.points.last?.value, points: performance.points,
                            yearPercent: performance.percent)
        .padding()
        .background(Color(.bgCanvas))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}
