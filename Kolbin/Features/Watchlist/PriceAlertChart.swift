import Charts
import SwiftUI

// Graf ceny za poslední měsíc v Novém upozornění (Figma): čára s plochou pod ní
// a vodorovná čárkovaná čára cílové ceny se štítkem „Cíl“. Cíl nad cenou je zelený,
// cíl pod cenou červený – stejně jako štítek s rozdílem od aktuální ceny.
struct PriceAlertChart: View {
    let points: [ValuePoint]   // cena po dnech v měně cíle, od nejstarší
    let target: Decimal?       // cílová cena; nil = cíl ještě není zadaný
    let direction: AlertDirection

    var body: some View {
        let domain = yDomain
        Chart {
            ForEach(points, id: \.date) { point in
                AreaMark(x: .value("Den", point.date),
                         yStart: .value("Cena", domain.lowerBound),
                         yEnd: .value("Cena", double(point.value)))
                    .foregroundStyle(LinearGradient(colors: [Color(.chart1).opacity(0.18), Color(.chart1).opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("Den", point.date), y: .value("Cena", double(point.value)))
                    .foregroundStyle(Color(.chart1))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let target {
                RuleMark(y: .value("Cíl", double(target)))
                    .foregroundStyle(targetColor)
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 5]))
                    // Štítek „Cíl“ vpravo nad čarou (u cíle pod cenou pod čarou).
                    .annotation(position: direction == .above ? .top : .bottom, alignment: .trailing, spacing: 4) {
                        Text("Cíl")
                            .textStyle(.smallBold)
                            .foregroundStyle(.white)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 2)
                            .background(targetColor, in: Capsule())
                    }
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartXScale(domain: (points.first?.date ?? Date())...(points.last?.date ?? Date()))
        .chartYScale(domain: domain)
        // VoiceOver přečte cílovou cenu u velkého čísla nad grafem, graf je jen ilustrace.
        .accessibilityHidden(true)
    }

    private var targetColor: Color {
        direction == .above ? Color(.statusPositive) : Color(.statusNegative)
    }

    // Rozsah osy Y: ceny i cíl, nahoře a dole 15 % navíc, aby se vešel štítek „Cíl“.
    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value) + (target.map { [$0] } ?? [])
        let low = values.min() ?? 0
        let high = values.max() ?? 0
        let margin = high > low ? (high - low) * 15 / 100 : max(high / 100, 1)
        return double(low - margin)...double(high + margin)
    }

    // Graf potřebuje Double; jde jen o polohu čáry, s penězi se tu nepočítá.
    private func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}

#Preview {
    let today = DateOnly.today
    let points = (0..<30).map { day in
        ValuePoint(date: DateOnly.calendar.date(byAdding: .day, value: day - 29, to: today) ?? today,
                   value: Decimal(3900 + day * 8 + (day % 5) * 20))
    }
    return PriceAlertChart(points: points, target: 4300, direction: .above)
        .frame(height: 150)
        .padding()
}
