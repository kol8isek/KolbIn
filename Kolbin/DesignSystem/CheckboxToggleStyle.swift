import SwiftUI

// Zaškrtávací políčko (souhlas s podmínkami na obrazovce Registrace).
// Je to styl pro systémový Toggle: vlevo čtvereček, vpravo popisek.
// Klepnutí na čtvereček ho zaškrtne; v popisku mohou být odkazy.
//
//     Toggle(isOn: $agrees) { Text("Souhlasím…") }
//         .toggleStyle(CheckboxToggleStyle())
struct CheckboxToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Button {
                configuration.isOn.toggle()
            } label: {
                RoundedRectangle(cornerRadius: 7)
                    .fill(configuration.isOn ? Color(.buttonPrimary) : Color(.bgSurface))
                    .overlay {
                        if configuration.isOn {
                            Image(systemName: "checkmark")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundStyle(Color(.buttonOnPrimary))
                        } else {
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(Color(.borderStrong), lineWidth: 1.5)
                        }
                    }
                    .frame(width: 24, height: 24)
                    // Plocha pro klepnutí 44 × 44 bodů, rozložení zůstane stejné.
                    .padding(10)
                    .contentShape(Rectangle())
                    .padding(-10)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Souhlas")
            .accessibilityValue(configuration.isOn ? "Zaškrtnuto" : "Nezaškrtnuto")

            configuration.label
        }
    }
}
