import SwiftUI

// Možnost přepínače: výčet (enum), který zná svoje popisky. Takový výčet je třeba
// ChartPeriod (1D, 1M, …) nebo WatchlistSection (Seznamy, Upozornění).
// CaseIterable: přepínač ukáže všechny případy výčtu v pořadí, v jakém jsou napsané.
protocol SegmentOption: CaseIterable, Hashable {
    // Popisek na přepínači.
    var title: String { get }
    // Popisek pro VoiceOver, když by zkratka nebyla srozumitelná („1M“ → „Měsíc“).
    var spokenTitle: String { get }
}

extension SegmentOption {
    // Výchozí popisek pro VoiceOver je stejný jako na přepínači.
    var spokenTitle: String { title }
}

// Přepínač ve tvaru kapsle (komponenta Období z Figmy). Přepíná období grafu i části
// obrazovky, jako Seznamy | Upozornění ve Sledovaných. Má dvě podoby podle plochy,
// na které leží: běžná karta, nebo tmavě modrá plocha značky.
//
//     SegmentedPicker(selection: $section)                  // na kartě
//     PeriodPicker(selection: $period, surface: .brand)     // na ploše značky
//
// <Option: SegmentOption> znamená, že přepínač funguje s jakýmkoli výčtem, který
// splňuje SegmentOption (generický typ). Který to je, pozná Swift z předaného $selection.
struct SegmentedPicker<Option: SegmentOption>: View {
    enum Surface {
        case card   // Povrch=Karta – šedý podklad, vybraná možnost bílá se stínem
        case brand  // Povrch=Značka – poloprůhledný podklad na tmavě modré ploše
    }

    // @Binding: vybraná možnost patří obrazovce, která přepínač používá,
    // přepínač ji jen čte a mění.
    @Binding var selection: Option
    var surface: Surface = .card
    // Počet za popiskem možnosti, např. „Upozornění (4)“. Možnost bez počtu nebo
    // s nulou ho nemá.
    var counts: [Option: Int] = [:]

    // Jmenný prostor pro matchedGeometryEffect: díky němu SwiftUI pozná, že bílá
    // kapsle u staré a nové možnosti je „ta samá“, a plynule ji přesune.
    @Namespace private var selectionAnimation
    // Zda má uživatel zapnuté Zpřístupnění → Pohyb → Omezit pohyb.
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(Option.allCases), id: \.self) { option in
                segment(for: option)
            }
        }
        .padding(4)
        // Výška 40 bodů jako ve Figmě; při velkém písmu se přepínač zvětší.
        .frame(minHeight: 40)
        .background(trackColor, in: Capsule())
    }

    // Jedna možnost na přepínači.
    private func segment(for option: Option) -> some View {
        let isSelected = option == selection
        return Button {
            // Bílá kapsle se na novou možnost přesune s krátkou pružnou animací,
            // jako u systémového segmentového ovladače. Při omezeném pohybu
            // se jen prolne na novém místě.
            withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.3)) {
                selection = option
            }
        } label: {
            Text(label(for: option))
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
                                .matchedGeometryEffect(id: "vybraná možnost", in: selectionAnimation)
                        }
                    }
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenLabel(for: option))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    // „Upozornění (4)“, nebo jen „Upozornění“, když počet není.
    private func label(for option: Option) -> String {
        guard let count = counts[option], count > 0 else { return option.title }
        return "\(option.title) (\(count.formatted()))"
    }

    // Pro VoiceOver bez závorek: „Upozornění, 4“.
    private func spokenLabel(for option: Option) -> String {
        guard let count = counts[option], count > 0 else { return option.spokenTitle }
        return "\(option.spokenTitle), \(count.formatted())"
    }

    // Vybraná možnost je bílá kapsle; na kartě navíc se stínem karty.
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
