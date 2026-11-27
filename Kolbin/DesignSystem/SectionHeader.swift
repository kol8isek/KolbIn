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
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(Color(.textBrand))
                }
                .buttonStyle(.plain)
            }
        }
    }
}
