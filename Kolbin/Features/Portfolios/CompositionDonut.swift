import SwiftUI
import Charts

// Koláčový graf složení portfolia (prstenec) podle Figmy: díly od největšího, začínají
// ve dvanácti hodinách a jdou po směru hodinových ručiček, mezi díly je úzká mezera.
// Uprostřed je libovolný obsah (celková hodnota, počet aktiv). Používá ho karta
// Složení portfolia na Přehledu i obrazovka Složení portfolia.
struct CompositionDonut<Center: View>: View {
    let slices: [CompositionSlice]
    let size: CGFloat           // průměr grafu
    let ringWidth: CGFloat      // tloušťka prstence
    @ViewBuilder var center: Center

    var body: some View {
        // enumerated: graf potřebuje k dílu i jeho pořadí, podle pořadí má díl barvu.
        Chart(Array(slices.enumerated()), id: \.element.id) { item in
            // SectorMark = jeden díl koláče, velký podle hodnoty. innerRadius udělá
            // z koláče prstenec, angularInset mezeru mezi díly (v bodech na každé straně).
            SectorMark(angle: .value("Hodnota", NSDecimalNumber(decimal: item.element.value).doubleValue),
                       innerRadius: .ratio(1 - 2 * ringWidth / size),
                       angularInset: 1.5)
                .foregroundStyle(compositionColor(at: item.offset))
        }
        .frame(width: size, height: size)
        // Podíly přečte VoiceOver z legendy vedle grafu, samotný graf přeskočí.
        .accessibilityHidden(true)
        .overlay {
            center
                // Při velkém písmu se text uprostřed zmenší, aby nepřesáhl prstenec.
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .padding(ringWidth + 6)
        }
    }
}

// Barva dílu podle pořadí: největší díl chart/1, druhý chart/2, třetí chart/3
// a čtvrtý (nebo Ostatní) chart/4. Víc dílů graf nemá (PortfolioComposition.maxSlices).
func compositionColor(at index: Int) -> Color {
    let colors = [Color(.chart1), Color(.chart2), Color(.chart3), Color(.chart4)]
    return colors[min(index, colors.count - 1)]
}

// Formát podílu v legendě: celá procenta („58 %“). Díl pod 1 % má jedno desetinné
// místo („0,4 %“), aby u něj nebylo 0 %.
func compositionPercentFormat(_ share: Decimal) -> Decimal.FormatStyle.Percent {
    .percent.precision(.fractionLength(share < Decimal(1) / 100 ? 1 : 0))
}

#Preview {
    let slices = [
        CompositionSlice(id: "stock", title: "Akcie", value: 724_147, share: Decimal(58) / 100),
        CompositionSlice(id: "etf", title: "ETF", value: 337_103, share: Decimal(27) / 100),
        CompositionSlice(id: "crypto", title: "Krypto", value: 187_280, share: Decimal(15) / 100),
    ]
    return CompositionDonut(slices: slices, size: 220, ringWidth: 31) {
        VStack(spacing: 2) {
            Text("1 248 530 Kč")
                .textStyle(.heading3)
            Text("celkem · 24 aktiv")
                .textStyle(.smallRegular)
                .foregroundStyle(Color(.textSecondary))
        }
    }
    .padding()
}
