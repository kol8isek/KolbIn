import SwiftUI

// Karta Celková hodnota na Přehledu podle Figmy: tmavě modrá plocha značky s hodnotou
// všech účtů, ziskem za zvolené období, grafem z teček a přepínačem období.
struct OverviewHeroCard: View {
    let value: Decimal                  // celková hodnota dnes, v Kč
    // Graf a zisk za zvolené období; nil = graf 1D zatím nemá ceny během dne.
    let performance: PeriodPerformance?
    let step: ColumnStep                // jak daleko od sebe jsou sloupce grafu
    @Binding var period: ChartPeriod
    // Ceny a kurzy se teprve načítají a čísla by byla neúplná – místo nich kolečko.
    var isWaiting = false
    // Ceny během dne (graf 1D) se teprve načítají – místo grafu kolečko.
    var isLoadingChart = false

    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Celková hodnota")
                    .textStyle(.textRegular)
                    .foregroundStyle(.white.opacity(0.85))

                if isWaiting {
                    ProgressView()
                        .tint(.white)
                        .frame(height: 48)
                } else {
                    Text(value, format: .currency(code: "CZK").precision(.fractionLength(0)))
                        .textStyle(.numberHero)
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .numberTransition(value: value)
                    if let performance {
                        profitRow(performance)
                    }
                }
            }

            if !isWaiting {
                if let performance {
                    ValueDotChart(values: performance.points.map(\.value),
                                  labels: Self.labels(for: step, dates: performance.points.map(\.date), locale: locale))
                        // VoiceOver přečte graf jako jeden prvek s nejnižší a nejvyšší hodnotou.
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Graf hodnoty portfolia")
                        .accessibilityValue(chartDescription(performance))
                } else {
                    chartPlaceholder
                }
            }

            PeriodPicker(selection: $period, surface: .brand)
                // Přepínač má jen svou přirozenou výšku, ani když je kolem víc místa.
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background { BrandBackground() }
        .clipShape(RoundedRectangle(cornerRadius: 24))
        .cardShadow()
    }

    // Místo grafu 1D, dokud nejsou ceny během dne: kolečko, nebo vysvětlení.
    // Výška zhruba jako graf, aby se karta při přepínání nezmenšovala.
    @ViewBuilder private var chartPlaceholder: some View {
        Group {
            if isLoadingChart {
                ProgressView()
                    .tint(.white)
            } else {
                Text("Průběh posledního obchodního dne zatím nemáme.")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 90)
    }

    // „↗ 137 980 Kč · 12,4 %  za poslední rok“. Když se vedle sebe nevejdou
    // (velké písmo), je text pod štítkem.
    private func profitRow(_ performance: PeriodPerformance) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                profitBadge(performance)
                periodText
            }
            VStack(alignment: .leading, spacing: 6) {
                profitBadge(performance)
                periodText
            }
        }
    }

    private func profitBadge(_ performance: PeriodPerformance) -> some View {
        let profit = performance.profit
        var text = abs(profit).formatted(.currency(code: "CZK").precision(.fractionLength(0)).locale(locale))
        if let percent = performance.percent {
            text += " · " + abs(percent).formatted(.percent.precision(.fractionLength(1)).locale(locale))
        }
        let kind: Badge.Kind = profit > 0 ? .positive : (profit < 0 ? .negative : .neutral)
        let icon: String? = profit > 0 ? "arrow.up.right" : (profit < 0 ? "arrow.down.right" : nil)

        return Badge(text, kind: kind, icon: icon)
            // Plocha značky je tmavá i ve světlém režimu, proto štítek bere barvy
            // tmavého režimu (světle zelený text na tmavém podkladu jako ve Figmě).
            .environment(\.colorScheme, .dark)
            // VoiceOver šipku nevidí, dostane proto čísla se znaménkem.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityProfit(performance))
    }

    private var periodText: some View {
        Text(period.profitPeriodText)
            .textStyle(.textRegular)
            .foregroundStyle(.white.opacity(0.85))
            .lineLimit(1)
    }

    private func accessibilityProfit(_ performance: PeriodPerformance) -> String {
        var text = "Zisk \(period.profitPeriodText) "
            + performance.profit.formatted(.currency(code: "CZK").precision(.fractionLength(0))
                .sign(strategy: .always()).locale(locale))
        if let percent = performance.percent {
            text += ", " + percent.formatted(.percent.precision(.fractionLength(1))
                .sign(strategy: .always()).locale(locale))
        }
        return text
    }

    // „Nejnižší 1 100 000 Kč, nejvyšší 1 248 530 Kč“ pro VoiceOver.
    private func chartDescription(_ performance: PeriodPerformance) -> String {
        let values = performance.points.map(\.value)
        guard let low = values.min(), let high = values.max() else { return "" }
        let format = Decimal.FormatStyle.Currency(code: "CZK").precision(.fractionLength(0)).locale(locale)
        return "Nejnižší \(low.formatted(format)), nejvyšší \(high.formatted(format))"
    }

    // MARK: - Popisky sloupců

    // Popisky pod sloupci podle kroku grafu. Popisků je jen tolik, aby se nepřekrývaly.
    // timeZone: v jaké zóně se ukazují hodiny grafu 1D (v aplikaci zóna telefonu).
    static func labels(for step: ColumnStep, dates: [Date], locale: Locale,
                       timeZone: TimeZone = .current) -> [String?] {
        dates.indices.map { index in
            let date = dates[index]
            // Kolikátý sloupec od konce (dnešek je 0) – popisky se počítají od dneška.
            let fromEnd = dates.count - 1 - index
            switch step {
            case .minutes(let stepMinutes):
                // Graf 1D: celé hodiny („15:00“), a jen každá druhá, třetí… hodina,
                // aby mezi popisky bylo aspoň 6 sloupců.
                let columnsPerHour = 60 / stepMinutes
                let everyHours = [1, 2, 3, 4, 6, 12].first { $0 * columnsPerHour >= 6 } ?? 12
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = timeZone
                let time = calendar.dateComponents([.hour, .minute], from: date)
                guard time.minute == 0, (time.hour ?? 0) % everyHours == 0 else { return nil }
                return date.formatted(Date.FormatStyle(locale: locale, timeZone: timeZone).hour().minute())
            case .day:
                // Každý sedmý den: „5. 12.“, „28. 11.“…
                return fromEnd % 7 == 0 ? DateOnly.dayAndMonth(date, locale: locale) : nil
            case .week:
                // Zkratka měsíce u prvního týdne v měsíci. První sloupec grafu dostane
                // popisek, jen když jsou i další dva ve stejném měsíci (jinak by se
                // popisky překrývaly).
                if index == 0 {
                    let hasRoom = dates.count > 2 && month(of: dates[2]) == month(of: date)
                    return hasRoom ? DateOnly.shortMonth(date, locale: locale) : nil
                }
                guard month(of: dates[index - 1]) != month(of: date) else { return nil }
                return DateOnly.shortMonth(date, locale: locale)
            case .month:
                // Nejvýš 12 popisků, u delšího období každý druhý (třetí…) měsíc.
                let every = (dates.count + 11) / 12
                return fromEnd % every == 0 ? DateOnly.shortMonth(date, locale: locale) : nil
            case .quarter:
                // Rok u prvního čtvrtletí každého roku.
                guard index > 0, year(of: dates[index - 1]) != year(of: date) else { return nil }
                return DateOnly.year(date, locale: locale)
            case .year:
                // Nejvýš 8 letopočtů, aby se vešly vedle sebe.
                let every = (dates.count + 7) / 8
                return fromEnd % every == 0 ? DateOnly.year(date, locale: locale) : nil
            }
        }
    }

    private static func month(of date: Date) -> Int {
        DateOnly.calendar.component(.month, from: date)
    }

    private static func year(of date: Date) -> Int {
        DateOnly.calendar.component(.year, from: date)
    }
}

private extension ChartPeriod {
    // Za jaké období je zisk („za poslední rok“).
    var profitPeriodText: String {
        switch self {
        case .day: return "za poslední obchodní den"
        case .month: return "za poslední měsíc"
        case .halfYear: return "za posledních 6 měsíců"
        case .year: return "za poslední rok"
        case .all: return "od prvního obchodu"
        }
    }
}

#Preview {
    // Graf z ukázkových dat: hodnota všech účtů po týdnech od prvního obchodu.
    let assets = Dictionary(uniqueKeysWithValues: SampleData.assets.map { ($0.id, $0) })
    let latest = Dictionary(uniqueKeysWithValues: SampleData.prices.map { ($0.assetId, $0) })
    let history = Dictionary(grouping: SampleData.priceHistory + SampleData.prices, by: \.assetId)
    let today = DateOnly.today
    let firstTrade = SampleData.transactions.map(\.tradeDate).min() ?? today
    let columns = PortfolioHistory.columns(for: .all, firstTrade: firstTrade, today: today)
    let performance = PortfolioHistory.performance(
        start: PortfolioHistory.startDate(for: .all, firstTrade: firstTrade, today: today),
        columns: columns.dates, transactions: SampleData.transactions, assets: assets, latest: latest,
        history: history.mapValues { $0.sorted { $0.priceDate < $1.priceDate } },
        converter: CurrencyConverter(rates: SampleData.rates))
    return OverviewHeroCard(value: performance.points.last?.value ?? 0, performance: performance,
                            step: columns.step, period: .constant(.all))
        .padding()
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}
