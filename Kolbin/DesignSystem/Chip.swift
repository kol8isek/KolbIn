import SwiftUI

// Čip z Figmy: filtry a přepínání seznamů, např. „Vše · Aktiva · Účty“ v hledání.
// Vybraný čip má barvu hlavního tlačítka, ostatní jsou bílé s tenkým okrajem.
struct Chip: View {
    let title: String
    let isSelected: Bool
    // Roztáhnout čip na šířku, kterou mu dá řádek (rychlé volby v Novém upozornění
    // mají všechny stejnou šířku).
    var fillsWidth = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .textStyle(.descriptionBold)
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color(.buttonOnPrimary) : Color(.textPrimary))
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                // Výška 36 bodů jako ve Figmě; při velkém písmu se čip zvětší.
                .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: 36)
                .background(isSelected ? Color(.buttonPrimary) : Color(.bgSurface), in: Capsule())
                .overlay {
                    // Nevybraný čip má okraj, aby byl vidět i na bílé kartě.
                    if !isSelected {
                        Capsule().strokeBorder(Color(.borderSubtle), lineWidth: 1)
                    }
                }
                // Plocha pro klepnutí je vyšší než čip (44 bodů podle Apple),
                // ale rozložení zůstane stejné: okraj se přidá a hned zase ubere.
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .padding(.vertical, -4)
        }
        // Při stisku se čip jemně zmenší, stejně jako tlačítka (styl je v AppButtonStyle.swift).
        .buttonStyle(PressableButtonStyle())
        // VoiceOver přečte, který čip je vybraný.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
