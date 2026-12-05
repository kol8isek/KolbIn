import SwiftUI

// Období grafu. Popisky jsou podle Figmy: 1D, 1M, 6M, 1R, Vše.
enum ChartPeriod: CaseIterable {
    case day, month, halfYear, year, all

    // Krátký popisek na přepínači.
    var title: String {
        switch self {
        case .day: return "1D"
        case .month: return "1M"
        case .halfYear: return "6M"
        case .year: return "1R"
        case .all: return "Vše"
        }
    }

    // Celý název pro VoiceOver – zkratku „1M“ by nevidomý uživatel nepochopil.
    var spokenTitle: String {
        switch self {
        case .day: return "Den"
        case .month: return "Měsíc"
        case .halfYear: return "Půl roku"
        case .year: return "Rok"
        case .all: return "Vše"
        }
    }
}

// Přepínač období grafu (komponenta Období z Figmy).
// Má dvě podoby podle plochy, na které leží: běžná karta, nebo tmavě modrá plocha značky.
//
//     PeriodPicker(selection: $period)                   // na kartě
//     PeriodPicker(selection: $period, surface: .brand)  // na ploše značky
//     PeriodPicker(selection: $period, periods: [.month, .year])  // jen některá období
struct PeriodPicker: View {
    enum Surface {
        case card   // Povrch=Karta – šedý podklad, vybrané období bílé se stínem
        case brand  // Povrch=Značka – poloprůhledný podklad na tmavě modré ploše
    }

    // @Binding: vybrané období patří obrazovce, která přepínač používá,
    // přepínač ho jen čte a mění.
    @Binding var selection: ChartPeriod
    var surface: Surface = .card
    // Která období přepínač nabízí (Přehled zatím bez 1D – přibude v kroku 4.3).
    var periods: [ChartPeriod] = ChartPeriod.allCases

    // Jmenný prostor pro matchedGeometryEffect: díky němu SwiftUI pozná, že bílá
    // kapsle u starého a nového období je „ta samá“, a plynule ji přesune.
    @Namespace private var selectionAnimation
    // Zda má uživatel zapnuté Zpřístupnění → Pohyb → Omezit pohyb.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(periods, id: \.self) { period in
                segment(for: period)
            }
        }
        .padding(4)
        // Výška 40 bodů jako ve Figmě; při velkém písmu se přepínač zvětší.
        .frame(minHeight: 40)
        .background(trackColor, in: Capsule())
    }

    // Jedno období na přepínači.
    private func segment(for period: ChartPeriod) -> some View {
        let isSelected = period == selection
        return Button {
            // Bílá kapsle se na nové období přesune s krátkou pružnou animací,
            // jako u systémového segmentového ovladače. Při omezeném pohybu
            // se jen prolne na novém místě.
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)) {
                selection = period
            }
        } label: {
            Text(period.title)
                .textStyle(.descriptionBold)
                .lineLimit(1)
                .minimumScaleFactor(0.7)   // při velkém písmu se popisek raději trochu zmenší
                .foregroundStyle(isSelected ? selectedTextColor : textColor)
                .padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if isSelected {
                        if reduceMotion {
                            selectedBackground
                        } else {
                            selectedBackground
                                .matchedGeometryEffect(id: "vybrané období", in: selectionAnimation)
                        }
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(period.spokenTitle)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // Vybrané období je bílá kapsle; na kartě navíc se stínem karty.
    @ViewBuilder private var selectedBackground: some View {
        switch surface {
        case .card:
            Capsule()
                .fill(Color(.bgSurface))
                .cardShadow()
        case .brand:
            Capsule()
                .fill(.white)
        }
    }

    private var trackColor: Color {
        switch surface {
        case .card: return Color(.bgSurface2)
        case .brand: return .white.opacity(0.12)
        }
    }

    private var textColor: Color {
        switch surface {
        case .card: return Color(.textSecondary)
        case .brand: return .white.opacity(0.75)
        }
    }

    private var selectedTextColor: Color {
        switch surface {
        case .card: return Color(.textPrimary)
        case .brand: return Color(.bgBrand)
        }
    }
}
