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
struct PeriodPicker: View {
    enum Surface {
        case card   // Povrch=Karta – šedý podklad, vybrané období bílé se stínem
        case brand  // Povrch=Značka – poloprůhledný podklad na tmavě modré ploše
    }

    // @Binding: vybrané období patří obrazovce, která přepínač používá,
    // přepínač ho jen čte a mění.
    @Binding var selection: ChartPeriod
    var surface: Surface = .card

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ChartPeriod.allCases, id: \.self) { period in
                segment(for: period)
            }
        }
        .padding(4)
        .frame(height: 40)
        .background(trackColor, in: Capsule())
    }

    // Jedno období na přepínači.
    private func segment(for period: ChartPeriod) -> some View {
        let isSelected = period == selection
        return Button {
            // Výběr se změní s krátkou animací (bílá kapsle se plynule prolne).
            withAnimation(.easeInOut(duration: 0.2)) {
                selection = period
            }
        } label: {
            Text(period.title)
                .textStyle(.descriptionBold)
                .foregroundStyle(isSelected ? selectedTextColor : textColor)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    if isSelected {
                        selectedBackground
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
