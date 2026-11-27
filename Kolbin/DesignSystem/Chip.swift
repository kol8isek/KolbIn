import SwiftUI

// Čip z Figmy: filtry a přepínání seznamů, např. „Vše · Aktiva · Účty“ v hledání.
// Vybraný čip má barvu hlavního tlačítka, ostatní jsou bílé s tenkým okrajem.
struct Chip: View {
    let title: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .textStyle(.descriptionBold)
                .lineLimit(1)
                .foregroundStyle(isSelected ? Color(.buttonOnPrimary) : Color(.textPrimary))
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(isSelected ? Color(.buttonPrimary) : Color(.bgSurface), in: Capsule())
                .overlay {
                    // Nevybraný čip má okraj, aby byl vidět i na bílé kartě.
                    if !isSelected {
                        Capsule().strokeBorder(Color(.borderSubtle), lineWidth: 1)
                    }
                }
        }
        .buttonStyle(.plain)
        // VoiceOver přečte, který čip je vybraný.
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
