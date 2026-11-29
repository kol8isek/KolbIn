import SwiftUI

// Pole pro šestimístný kód (ověření e-mailu, později PIN) podle Figmy:
// šest políček vedle sebe. Doopravdy se píše do jednoho neviditelného textového
// pole přes celou šířku; políčka jen ukazují, co je v něm napsané.
struct CodeField: View {
    @Binding var code: String
    var length: Int = 6

    @FocusState private var isFocused: Bool

    var body: some View {
        ZStack {
            HStack(spacing: 10) {
                ForEach(0..<length, id: \.self) { index in
                    digitBox(at: index)
                }
            }
            .accessibilityHidden(true)

            // Neviditelné pole: přijímá číslice z klávesnice. .oneTimeCode znamená, že iOS
            // nad klávesnicí nabídne kód, který přišel do Mailu nebo Zpráv.
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($isFocused)
                // Text i kurzor jsou průhledné, číslice ukazují políčka pod polem.
                .foregroundStyle(.clear)
                .tint(.clear)
                // Úplně neviditelné pole (opacity 0) by nereagovalo na klepnutí, proto 0,02.
                .opacity(0.02)
                .accessibilityLabel("Ověřovací kód")
        }
        // Klávesnice se ukáže hned, jak se obrazovka otevře.
        .onAppear { isFocused = true }
        // Povolí jen číslice a nejvýš tolik znaků, kolik má kód.
        .onChange(of: code) {
            let digits = String(code.filter(\.isNumber).prefix(length))
            if digits != code {
                code = digits
            }
        }
    }

    // Jedno políčko. Políčko, do kterého se píše jako další, má okraj v barvě značky a kurzor.
    private func digitBox(at index: Int) -> some View {
        let digits = Array(code)
        let isCurrent = isFocused && index == min(digits.count, length - 1)
        return ZStack {
            if index < digits.count {
                Text(String(digits[index]))
                    .textStyle(.heading2)
                    .foregroundStyle(Color(.textPrimary))
            } else if isCurrent {
                Rectangle()
                    .fill(Color(.textBrand))
                    .frame(width: 2, height: 24)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 56)
        .background {
            RoundedRectangle(cornerRadius: 14)
                .fill(Color(.bgSurface))
                .cardShadow()
        }
        .overlay {
            RoundedRectangle(cornerRadius: 14)
                .strokeBorder(isCurrent ? Color(.textBrand) : .clear, lineWidth: 1.5)
        }
    }
}
