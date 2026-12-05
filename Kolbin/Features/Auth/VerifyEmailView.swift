import SwiftUI

// Obrazovka Ověření e-mailu: šestimístný kód, který server poslal po registraci.
// Když kód sedí, server uživatele přihlásí a aplikace se sama přepne na záložky.
struct VerifyEmailView: View {
    @Environment(AccountService.self) private var account
    let email: String
    @Binding var path: [AuthRoute]

    @State private var code = ""
    @State private var errorMessage: String?
    @State private var isVerifying = false
    // Kód jde poslat znovu až po minutě (častěji to server nedovolí). Pamatuje se čas, kdy to
    // půjde, ne jen zbývající sekundy: když si uživatel odskočí do e-mailu, aplikace na pozadí
    // neběží a odpočet by se zastavil.
    @State private var resendAvailableAt = Date().addingTimeInterval(60)
    @State private var secondsUntilResend = 60
    @State private var isResending = false

    var body: some View {
        AuthScreenLayout {
            VStack(spacing: 28) {
                AuthIconHeader(
                    systemImage: "envelope",
                    title: "Zkontrolujte e-mail",
                    // Texty spojené pomocí + tvoří jeden odstavec; adresa je tučně a tmavší.
                    message: Text("Poslali jsme 6místný kód na adresu\n")
                        + Text(email).fontWeight(.semibold).foregroundStyle(Color(.textPrimary))
                )

                CodeField(code: $code)

                resendRow

                if let errorMessage {
                    FormErrorText(errorMessage)
                }
            }
        } actions: {
            Button {
                verify()
            } label: {
                if isVerifying {
                    ProgressView()
                        .tint(Color(.buttonOnPrimary))
                } else {
                    Text("Ověřit e-mail")
                }
            }
            .buttonStyle(AppButtonStyle(.primary))
            .disabled(code.count < 6 || isVerifying)
        } secondaryActions: {
            // Zpět na obrazovku, odkud uživatel přišel (registrace nebo přihlášení).
            Button("Změnit e-mail") {
                path.removeLast()
            }
            .buttonStyle(AppButtonStyle(.quiet))
        }
        .onChange(of: code) {
            errorMessage = nil
            // Po zadání poslední číslice se kód ověří sám.
            if code.count == 6 {
                verify()
            }
        }
        // Odpočet do dalšího poslání kódu. .task(id:) se spustí znovu po každém poslání.
        .task(id: resendAvailableAt) {
            while !Task.isCancelled {
                let secondsLeft = resendAvailableAt.timeIntervalSinceNow.rounded(.up)
                secondsUntilResend = max(0, Int(secondsLeft))
                if secondsUntilResend == 0 {
                    return
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    // „Kód nepřišel? Poslat znovu za 0:42“, po odpočtu odkaz „Poslat znovu“.
    private var resendRow: some View {
        HStack(spacing: 4) {
            Text("Kód nepřišel?")
                .foregroundStyle(Color(.textSecondary))
            if secondsUntilResend > 0 {
                // Čas se formátuje podle nastavení telefonu (minuty:sekundy).
                Text("Poslat znovu za \(Duration.seconds(secondsUntilResend).formatted(.time(pattern: .minuteSecond)))")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(.textBrand))
                    .monospacedDigit()
            } else {
                Button("Poslat znovu") { resend() }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(.textBrand))
                    .buttonStyle(.plain)
                    .disabled(isResending)
            }
        }
        .textStyle(.descriptionRegular)
    }

    private func verify() {
        guard code.count == 6, !isVerifying else { return }
        isVerifying = true
        Task {
            do {
                try await account.verifySignUp(email: email, code: code)
            } catch {
                // Kód zůstane v políčkách, aby ho uživatel mohl opravit; chyba zmizí, až začne psát.
                errorMessage = error.localizedDescription
            }
            isVerifying = false
        }
    }

    private func resend() {
        isResending = true
        errorMessage = nil
        Task {
            do {
                try await account.resendSignUpCode(email: email)
                resendAvailableAt = Date().addingTimeInterval(60)
            } catch {
                errorMessage = error.localizedDescription
            }
            isResending = false
        }
    }
}

#Preview {
    NavigationStack {
        VerifyEmailView(email: "jan.novak@email.cz", path: .constant([]))
    }
    .environment(AccountService())
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}
