import SwiftUI

// Pole formuláře z Figmy: popisek nad polem a pole se zaoblením 16.
// Když uživatel do pole píše, dostane pole okraj v barvě značky a jemný stín.
//
//     FormField(label: "E-mail", text: $email, prompt: "jan.novak@email.cz", icon: "envelope")
//         .keyboardType(.emailAddress)
//
// Nastavení klávesnice (keyboardType, textContentType…) se píše za FormField
// a dostane se až k textovému poli uvnitř.
struct FormField: View {
    let label: String
    @Binding var text: String
    var prompt: String = ""      // šedý text v prázdném poli
    var icon: String? = nil      // ikona SF Symbols vlevo
    var suffix: String? = nil    // jednotka vpravo, např. „ks“ nebo „USD“
    var isSecure: Bool = false   // heslo: místo znaků tečky a tlačítko s okem
    var isValid: Bool = false    // zelená fajfka vpravo, když má hodnota správný tvar
    var canReveal: Bool = true   // u hesla tlačítko s okem (pole Potvrzení hesla ho ve Figmě nemá)

    // Vnitřní textová pole. Heslo má dvě (s tečkami a čitelné), ostatní pole jen jedno.
    private enum Input {
        case text, secure
    }

    // @FocusState sleduje, do kterého vnitřního pole uživatel právě píše (nil = do žádného).
    @FocusState private var focusedInput: Input?
    // Zda je heslo dočasně odkryté (klepnutím na oko).
    @State private var showsSecureText = false

    private var isFocused: Bool {
        focusedInput != nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label)
                .textStyle(.smallBold)
                .foregroundStyle(Color(.textSecondary))

            HStack(spacing: 8) {
                if let icon {
                    Image(systemName: icon)
                        .iconFont(size: 15, weight: .medium)
                        .foregroundStyle(Color(.textTertiary))
                        .frame(minWidth: 24)
                        .accessibilityHidden(true)
                        // Klepnutí na ikonu projde až na podklad pole a začne psaní.
                        .allowsHitTesting(false)
                }

                input
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textPrimary))

                if let suffix {
                    Text(suffix)
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textTertiary))
                        .allowsHitTesting(false)
                }

                if isValid {
                    Image(systemName: "checkmark")
                        .iconFont(size: 15, weight: .bold)
                        .foregroundStyle(Color(.statusPositive))
                        .accessibilityLabel("Správný tvar")
                        .allowsHitTesting(false)
                }

                if isSecure && canReveal {
                    Button {
                        let wasTyping = isFocused
                        showsSecureText.toggle()
                        // Psaní se přesune do pole, které je teď vidět, takže klávesnice zůstane otevřená.
                        if wasTyping {
                            startTyping()
                        }
                    } label: {
                        Image(systemName: showsSecureText ? "eye.slash" : "eye")
                            .iconFont(size: 15, weight: .medium)
                            .foregroundStyle(Color(.textTertiary))
                            .frame(width: 32, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(showsSecureText ? "Skrýt heslo" : "Zobrazit heslo")
                }
            }
            .padding(.horizontal, 16)
            // Výška 54 bodů jako ve Figmě; při velkém písmu se pole zvětší.
            .frame(minHeight: 54)
            .background {
                ZStack {
                    // Stín karty jen při psaní, jako ve Figmě.
                    if isFocused {
                        RoundedRectangle(cornerRadius: 16)
                            .fill(Color(.bgSurface))
                            .cardShadow()
                    }
                    // Podklad pole. Klepnutí kamkoli mimo text (vedle něj, nad ním) začne psaní,
                    // protože samotné textové pole reaguje jen na plochu s textem.
                    RoundedRectangle(cornerRadius: 16)
                        .fill(Color(.bgSurface))
                        .onTapGesture {
                            startTyping()
                        }
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .strokeBorder(isFocused ? Color(.textBrand) : Color(.borderSubtle),
                                  lineWidth: isFocused ? 1.5 : 1)
                    .allowsHitTesting(false)
            }
            .animation(.easeInOut(duration: 0.15), value: isFocused)
        }
    }

    // Vnitřní textové pole. U hesla jsou pod sebou dvě pole – s tečkami a čitelné –
    // a vidět je vždy jen jedno. Kdyby se pole při klepnutí na oko vyměnilo za nové,
    // ztratilo by klávesnici.
    @ViewBuilder private var input: some View {
        if isSecure {
            ZStack {
                SecureField(label, text: $text, prompt: promptText)
                    .focused($focusedInput, equals: .secure)
                    .opacity(showsSecureText ? 0 : 1)
                    .allowsHitTesting(!showsSecureText)
                    .accessibilityHidden(showsSecureText)
                TextField(label, text: $text, prompt: promptText)
                    .focused($focusedInput, equals: .text)
                    // Odkryté heslo klávesnice neopravuje a nenabízí ho jako návrh.
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .opacity(showsSecureText ? 1 : 0)
                    .allowsHitTesting(showsSecureText)
                    .accessibilityHidden(!showsSecureText)
            }
        } else {
            TextField(label, text: $text, prompt: promptText)
                .focused($focusedInput, equals: .text)
        }
    }

    // Šedý text v prázdném poli v barvě text/tertiary z design systému.
    private var promptText: Text {
        Text(prompt).foregroundStyle(Color(.textTertiary))
    }

    // Začne psaní do pole, které je právě vidět.
    private func startTyping() {
        focusedInput = (isSecure && !showsSecureText) ? .secure : .text
    }
}
