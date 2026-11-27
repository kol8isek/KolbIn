import SwiftUI

// Tlačítko z Figmy: výška 54 bodů, plně zaoblené (kapsle), přes celou šířku.
// Je to styl pro systémový Button, takže tlačítko se chová jako každé jiné
// (stisk, VoiceOver, zakázaný stav přes .disabled):
//
//     Button("Pokračovat") { … }
//         .buttonStyle(AppButtonStyle(.primary))
//
// S ikonou: Button { … } label: { Label("Transakce", systemImage: "plus") }
struct AppButtonStyle: ButtonStyle {
    // Varianty z vlastnosti „Typ“ ve Figmě.
    enum Kind {
        case primary    // Primární – hlavní akce obrazovky
        case secondary  // Sekundární – vedlejší akce
        case quiet      // Tichý – jen text, např. „Už mám účet – přihlásit se“
        case white      // Bílý – na tmavě modré ploše značky
    }

    let kind: Kind

    init(_ kind: Kind) {
        self.kind = kind
    }

    // Zda je tlačítko povolené. Zakázané tlačítko (.disabled(true)) se zašedí.
    @Environment(\.isEnabled) private var isEnabled

    // makeBody popisuje, jak tlačítko vypadá. configuration.label je jeho text
    // (nebo Label s ikonou), configuration.isPressed říká, zda ho uživatel drží.
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .textStyle(.textBold)
            .lineLimit(1)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(backgroundColor, in: Capsule())
            .contentShape(Capsule())
            // Při stisku tlačítko krátce zesvětlí, stejně jako systémová tlačítka.
            .opacity(configuration.isPressed ? 0.7 : 1)
            .opacity(isEnabled ? 1 : 0.4)
    }

    private var foregroundColor: Color {
        switch kind {
        case .primary: return Color(.buttonOnPrimary)
        case .secondary: return Color(.buttonOnSecondary)
        case .quiet: return Color(.textBrand)
        case .white: return Color(.bgBrand)
        }
    }

    private var backgroundColor: Color {
        switch kind {
        case .primary: return Color(.buttonPrimary)
        case .secondary: return Color(.buttonSecondary)
        case .quiet: return .clear
        case .white: return .white
        }
    }
}
