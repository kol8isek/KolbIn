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
        case destructive  // Červený text na bílé ploše, jako „Odhlásit se“ na obrazovce Více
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
            // Při velkém písmu se text zalomí do dvou řádků a tlačítko se zvětší,
            // místo aby se text ořízl.
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .foregroundStyle(foregroundColor)
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(backgroundColor, in: Capsule())
            .contentShape(Capsule())
            .pressEffect(isPressed: configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.4)
    }

    private var foregroundColor: Color {
        switch kind {
        case .primary: return Color(.buttonOnPrimary)
        case .secondary: return Color(.buttonOnSecondary)
        case .quiet: return Color(.textBrand)
        case .white: return Color(.bgBrand)
        case .destructive: return Color(.statusNegative)
        }
    }

    private var backgroundColor: Color {
        switch kind {
        case .primary: return Color(.buttonPrimary)
        case .secondary: return Color(.buttonSecondary)
        case .quiet: return .clear
        case .white: return .white
        case .destructive: return Color(.bgSurface)
        }
    }
}

// Styl pro tlačítka s vlastním vzhledem (např. čip), který přidá jen reakci na stisk.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .pressEffect(isPressed: configuration.isPressed)
    }
}

// Reakce na stisk: prvek se jemně zmenší na 97 %, podobně jako prvky v iOS.
// Když má uživatel zapnuté Omezit pohyb, prvek se místo zmenšení jen zesvětlí.
private struct PressEffect: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(isPressed && reduceMotion ? 0.7 : 1)
            .animation(.snappy(duration: 0.2), value: isPressed)
    }
}

extension View {
    func pressEffect(isPressed: Bool) -> some View {
        modifier(PressEffect(isPressed: isPressed))
    }
}
