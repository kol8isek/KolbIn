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
    // Kód jde poslat znovu až po minutě (častěji to server nedovolí).
    @State private var secondsUntilResend = 60
    @State private var resendCount = 0   // každé nové poslání spustí odpočet znovu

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
        // Odpočet do dalšího poslání kódu. .task(id:) se spustí znovu, když se změní resendCount.
        .task(id: resendCount) {
            secondsUntilResend = 60
            while secondsUntilResend > 0 {
                try? await Task.sleep(for: .seconds(1))
                secondsUntilResend -= 1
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
        Task {
            do {
                try await account.resendSignUpCode(email: email)
                resendCount += 1
            } catch {
                errorMessage = error.localizedDescription
            }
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
