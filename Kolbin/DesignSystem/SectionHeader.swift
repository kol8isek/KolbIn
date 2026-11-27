import SwiftUI

// Nadpis sekce z Figmy: titulek vlevo a volitelná akce vpravo („Vše ›“).
//
//     SectionHeader(title: "Moje účty")
//     SectionHeader(title: "Moje účty", actionTitle: "Vše (3)") { … }
struct SectionHeader: View {
    let title: String
    var actionTitle: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        HStack {
            Text(title)
                .textStyle(.heading3)
                .foregroundStyle(Color(.textPrimary))
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 8)

            // Akce se zobrazí, jen když má text i co udělat.
            if let actionTitle, let action {
                Button(action: action) {
                    HStack(spacing: 2) {
                        Text(actionTitle)
                            .textStyle(.descriptionBold)
                        Image(systemName: "chevron.right")
                            .iconFont(size: 12, weight: .semibold)
                    }
                    .foregroundStyle(Color(.textBrand))
                    // Odkaz je jen tak vysoký jako text (asi 19 bodů). Plocha pro klepnutí
                    // se zvětší na 44 bodů podle Apple, ale rozložení nadpisu zůstane stejné:
                    // okraj se přidá a hned zase ubere.
                    .padding(.vertical, 12)
                    .padding(.leading, 8)
                    .contentShape(Rectangle())
                    .padding(.vertical, -12)
                    .padding(.leading, -8)
                }
                .buttonStyle(.plain)
            }
        }
    }
}
