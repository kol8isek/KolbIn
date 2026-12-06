import Charts
import SwiftUI

// Graf ceny aktiva v korunách podle Figmy (Detail aktiva): čára s plochou pod ní
// a vpravo nejvyšší a nejnižší cena období. Když uživatel přejede prstem po grafu,
// ukáže se cena vybraného dne s čárkovanou svislou čarou a tečkou.
struct AssetPriceChart: View {
    let points: [ValuePoint]          // cena v Kč po dnech (u 1D po čtvrthodinách), od nejstarší
    // Okamžik pod prstem (chartXSelection), nil = nic není vybrané. Patří obrazovce,
    // aby šel výběr zrušit při změně období.
    @Binding var selectedDate: Date?
    // Graf 1D: popisek vybraného bodu ukáže i čas.
    var showsTime = false

    @Environment(\.locale) private var locale

    var body: some View {
        let low = points.map(\.value).min() ?? 0
        let high = points.map(\.value).max() ?? 0
        let selected = selectedDate.flatMap { AssetChart.nearest(to: $0, in: points) }
        // Plocha pod čárou je při výběru jen do vybraného dne, jako ve Figmě.
        let areaPoints = selected.map { selected in points.filter { $0.date <= selected.date } } ?? points

        Chart {
            ForEach(areaPoints, id: \.date) { point in
                AreaMark(x: .value("Den", point.date),
                         yStart: .value("Cena", double(low)),
                         yEnd: .value("Cena", double(point.value)))
                    .foregroundStyle(LinearGradient(colors: [Color(.chart1).opacity(0.18), Color(.chart1).opacity(0)],
                                                    startPoint: .top, endPoint: .bottom))
            }
            ForEach(points, id: \.date) { point in
                LineMark(x: .value("Den", point.date), y: .value("Cena", double(point.value)))
                    .foregroundStyle(Color(.chart1))
                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let selected {
                RuleMark(x: .value("Den", selected.date))
                    .foregroundStyle(Color(.textTertiary))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    // Popisek nad grafem; u okraje se posune dovnitř, aby nebyl uříznutý.
                    .annotation(position: .top, spacing: 6,
                                overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        selectionLabel(selected)
                    }
                PointMark(x: .value("Den", selected.date), y: .value("Cena", double(selected.value)))
                    .symbolSize(90)
                    .foregroundStyle(Color(.chart1))
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        // Čára vede od okraje k okraji a nahoře i dole má trochu místa.
        .chartXScale(domain: (points.first?.date ?? Date())...(points.last?.date ?? Date()))
        .chartYScale(domain: yDomain(low: low, high: high))
        // Podržením a posunem prstu se vybírá den (iOS 17).
        .chartXSelection(value: $selectedDate)
        // Telefon jemně ťukne při přechodu na další den.
        .sensoryFeedback(.selection, trigger: selected?.date)
        .overlay(alignment: .topTrailing) {
            extremeLabel("max", high)
        }
        .overlay(alignment: .bottomTrailing) {
            extremeLabel("min", low)
        }
        // Místo nad grafem pro popisek vybraného dne.
        .padding(.top, 40)
        // VoiceOver přečte graf jako jeden prvek s nejnižší a nejvyšší cenou.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Graf ceny v korunách")
        .accessibilityValue("Nejnižší \(currency(low)), nejvyšší \(currency(high))")
    }

    // „12. 10.  5 390 Kč“ v bílé kapsli nad vybraným dnem.
    private func selectionLabel(_ point: ValuePoint) -> some View {
        HStack(spacing: 8) {
            Text(dateText(point.date))
                .foregroundStyle(Color(.textSecondary))
            Text(currency(point.value))
                .textStyle(.descriptionBold)
                .foregroundStyle(Color(.textPrimary))
        }
        .textStyle(.descriptionRegular)
        .monospacedDigit()
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(Color(.bgSurface), in: Capsule())
        .cardShadow()
        // Průhledný okraj: u kraje obrazovky popisek nepřiléhá až k okraji.
        .padding(.horizontal, 12)
    }

    // „12. 10.“; u grafu 1D čas v časové zóně telefonu: „15:45“, a když to není
    // dnešek, i den: „4. 12. 15:45“.
    private func dateText(_ date: Date) -> String {
        guard showsTime else { return DateOnly.dayAndMonth(date, locale: locale) }
        let time = date.formatted(Date.FormatStyle(locale: locale).hour().minute())
        let day = DateOnly.day(of: date)
        return day == DateOnly.today ? time : "\(DateOnly.dayAndMonth(day, locale: locale)) \(time)"
    }

    // „max 5 520“ – bez měny, aby popisek nezakrýval čáru víc, než je nutné.
    private func extremeLabel(_ title: String, _ value: Decimal) -> some View {
        Text("\(title) \(value.formatted(.number.precision(.fractionLength(decimals(value))).locale(locale)))")
            .textStyle(.smallBold)
            .monospacedDigit()
            .foregroundStyle(Color(.textSecondary))
            .padding(.horizontal, 4)
            .background(Color(.bgCanvas).opacity(0.8), in: RoundedRectangle(cornerRadius: 4))
            .accessibilityHidden(true)
    }

    // Rozsah osy Y: od nejnižší do nejvyšší ceny a nahoře i dole 8 % navíc, aby čára
    // nelezla pod popisky. Stejné ceny (rovná čára) dostanou rozsah ±1 %.
    private func yDomain(low: Decimal, high: Decimal) -> ClosedRange<Double> {
        let margin = high > low ? (high - low) * Decimal(8) / 100 : max(high / 100, 1)
        return double(low - margin)...double(high + margin)
    }

    // Levná aktiva (pod 100 Kč) s haléři, jinak celé koruny.
    private func decimals(_ value: Decimal) -> Int {
        value < 100 ? 2 : 0
    }

    private func currency(_ value: Decimal) -> String {
        value.formatted(.currency(code: "CZK").precision(.fractionLength(decimals(value))).locale(locale))
    }

    // Graf potřebuje Double; jde jen o polohu čáry, s penězi se tu nepočítá.
    private func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }
}

#Preview {
    // Ukázková cena: 30 dní mírného růstu s výkyvy.
    let today = DateOnly.today
    let points = (0..<30).map { day in
        ValuePoint(date: DateOnly.calendar.date(byAdding: .day, value: day - 29, to: today) ?? today,
                   value: Decimal(4960 + day * 18 + (day % 4) * 40))
    }
    return AssetPriceChart(points: points, selectedDate: .constant(points[20].date))
        .frame(height: 240)
        .background(Color(.bgCanvas))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}
