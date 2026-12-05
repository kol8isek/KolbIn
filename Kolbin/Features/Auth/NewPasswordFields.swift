import SwiftUI

// Dvě pole pro nové heslo podle Figmy (Registrace, Nové heslo):
// Heslo s ukazatelem síly a Potvrzení hesla se zelenou fajfkou, když se hesla shodují.
struct NewPasswordFields: View {
    @Binding var password: String
    @Binding var confirmation: String
    // Kurzor řídí obrazovka, která pole používá (aby věděla, kdy se píše).
    var focusedField: FocusState<AuthField?>.Binding
    // Co se stane po stisku klávesy na klávesnici v posledním poli.
    var onSubmit: () -> Void

    private var passwordsMatch: Bool {
        !confirmation.isEmpty && confirmation == password
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 10) {
                FormField(label: "Heslo", text: $password, icon: "lock", isSecure: true)
                    // .newPassword: iOS nabídne vygenerovat silné heslo.
                    .textContentType(.newPassword)
                    .submitLabel(.next)
                    .focused(focusedField, equals: .password)
                    .onSubmit { focusedField.wrappedValue = .confirmation }

                PasswordStrengthMeter(strength: PasswordStrength(password: password))
            }

            FormField(label: "Potvrzení hesla", text: $confirmation, icon: "lock",
                      isSecure: true, isValid: passwordsMatch, canReveal: false)
                .textContentType(.newPassword)
                .submitLabel(.done)
                .focused(focusedField, equals: .confirmation)
                .onSubmit(onSubmit)
        }
    }
}

// Ukazatel síly hesla: čtyři dílky, slovní hodnocení a pravidla z Figmy.
struct PasswordStrengthMeter: View {
    let strength: PasswordStrength

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<4, id: \.self) { index in
                    Capsule()
                        .fill(index < strength.filledSegments ? color : Color(.bgSurface3))
                        .frame(height: 4)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: strength.filledSegments)

            HStack(alignment: .firstTextBaseline) {
                if let title {
                    Text(title)
                        .textStyle(.descriptionBold)
                        .foregroundStyle(color)
                }
                Spacer(minLength: 8)
                Text("min. 8 znaků · číslo · velké písmeno A–Z")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
                    .multilineTextAlignment(.trailing)
            }
        }
        // VoiceOver přečte hodnocení i pravidla najednou.
        .accessibilityElement(children: .combine)
    }

    private var title: String? {
        switch strength.level {
        case .empty: return nil
        case .weak: return "Slabé heslo"
        case .medium: return "Střední heslo"
        case .strong: return "Silné heslo"
        case .tooLong: return "Příliš dlouhé heslo"
        }
    }

    private var color: Color {
        switch strength.level {
        case .empty: return Color(.textTertiary)
        case .weak, .tooLong: return Color(.statusNegative)
        case .medium: return Color(.statusWarning)
        case .strong: return Color(.statusPositive)
        }
    }
}
