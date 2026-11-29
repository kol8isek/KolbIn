import SwiftUI

// Řádek nastavení z Figmy: ikona v modré dlaždici, název a na konci doplněk
// (hodnota se šipkou, přepínač nebo štítek). Řádky se skládají do karty
// Card(padding: 0, spacing: 0), stejně jako řádky aktiv.
//
//     SettingsRow(icon: "key", title: "Zdroje dat", accessory: .chevron(value: "Vše aktivní"))
//     SettingsRow(icon: "faceid", title: "Face ID", subtitle: "Odemknutí jedním pohledem",
//                 accessory: .toggle($faceID))
struct SettingsRow: View {
    // Co je na konci řádku.
    enum Accessory {
        case none
        case chevron(value: String? = nil)  // šipka, případně s hodnotou („CZK ›“)
        case toggle(Binding<Bool>)          // přepínač
        case badge(String, Badge.Kind)      // štítek („Povinné“)
    }

    let icon: String              // ikona SF Symbols
    let title: String
    var subtitle: String? = nil   // druhý řádek pod názvem
    var accessory: Accessory = .chevron()

    var body: some View {
        HStack(spacing: 12) {
            iconTile

            VStack(alignment: .leading, spacing: 2) {
                // S podtitulkem je název tučný, bez něj běžný (tak je to na obrazovkách ve Figmě).
                Text(title)
                    .textStyle(subtitle == nil ? .textRegular : .textBold)
                    .foregroundStyle(Color(.textPrimary))
                if let subtitle {
                    Text(subtitle)
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            accessoryView
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // Celý řádek reaguje na klepnutí, když je uvnitř tlačítka nebo NavigationLink.
        .contentShape(Rectangle())
    }

    // Dlaždice s ikonou. Řádek s podtitulkem je vyšší, proto má i větší dlaždici.
    private var iconTile: some View {
        let tileSize: CGFloat = subtitle == nil ? 34 : 40
        return Image(systemName: icon)
            .font(.system(size: subtitle == nil ? 16 : 18, weight: .medium))
            .foregroundStyle(Color(.textBrand))
            .frame(width: tileSize, height: tileSize)
            .background(Color(.bgBrandSoft), in: RoundedRectangle(cornerRadius: subtitle == nil ? 10 : 12))
            .accessibilityHidden(true)
    }

    @ViewBuilder private var accessoryView: some View {
        switch accessory {
        case .none:
            EmptyView()
        case .chevron(let value):
            if let value {
                Text(value)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
            }
            Image(systemName: "chevron.right")
                .iconFont(size: 13, weight: .semibold)
                .foregroundStyle(Color(.textTertiary))
        case .toggle(let isOn):
            SwitchToggle(title: title, isOn: isOn)
        case .badge(let text, let kind):
            Badge(text, kind: kind)
        }
    }
}

// Tenká čára mezi řádky v kartě. Začíná až za ikonou, aby ikony zůstaly vizuálně spojené.
//
//     RowDivider(leading: 68)   // za řádkem s podtitulkem (větší dlaždice)
struct RowDivider: View {
    var leading: CGFloat = 68

    var body: some View {
        Rectangle()
            .fill(Color(.borderSubtle))
            .frame(height: 1)
            .padding(.leading, leading)
    }
}
