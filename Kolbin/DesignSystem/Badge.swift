import SwiftUI

// Štítek z Figmy: malá kapsle s krátkým textem, např. „Ověřený účet“ nebo „Povinné“.
//
//     Badge("Ověřený účet", kind: .positive)
//     Badge("Shrnutí AI", kind: .brand, icon: "sparkles")
struct Badge: View {
    // Varianty z vlastnosti „Typ“ ve Figmě.
    enum Kind {
        case positive   // Pozitivní – zelený (zisk, ověřeno)
        case negative   // Negativní – červený (ztráta, chyba)
        case warning    // Varování – oranžový
        case brand      // Značka – modrý („Ve 2 účtech“)
        case neutral    // Neutrální – šedý („Povinné“, „Zpožděno 15 min“)
    }

    let text: String
    let kind: Kind
    let icon: String?   // volitelná ikona SF Symbols před textem

    init(_ text: String, kind: Kind = .neutral, icon: String? = nil) {
        self.text = text
        self.kind = kind
        self.icon = icon
    }

    var body: some View {
        HStack(spacing: 4) {
            if let icon {
                Image(systemName: icon)
                    .iconFont(size: 10, weight: .bold)
            }
            Text(text)
                .textStyle(.smallBold)
        }
        .lineLimit(1)
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        // Výška 24 bodů jako ve Figmě; při velkém písmu se štítek zvětší.
        .frame(minHeight: 24)
        .background(backgroundColor, in: Capsule())
    }

    private var foregroundColor: Color {
        switch kind {
        case .positive: return Color(.statusPositive)
        case .negative: return Color(.statusNegative)
        case .warning: return Color(.statusWarning)
        case .brand: return Color(.textBrand)
        case .neutral: return Color(.textSecondary)
        }
    }

    private var backgroundColor: Color {
        switch kind {
        case .positive: return Color(.statusPositiveSoft)
        case .negative: return Color(.statusNegativeSoft)
        case .warning: return Color(.statusWarningSoft)
        case .brand: return Color(.bgBrandSoft)
        case .neutral: return Color(.bgSurface2)
        }
    }
}
