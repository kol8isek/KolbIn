import SwiftUI

// Obrazovka Zapomenuté heslo: uživatel zadá e-mail a server mu pošle odkaz
// pro nastavení nového hesla. Po odeslání se obrazovka změní na potvrzení
// „Zkontrolujte e-mail“ (ve Figmě není, je složené ze stejných prvků).
struct ForgotPasswordView: View {
    @Environment(AccountService.self) private var account
    @Binding var path: [AuthRoute]

    @State private var email: String
    @State private var errorMessage: String?
    @State private var isSending = false
    @State private var wasSent = false
    @FocusState private var isEmailFocused: Bool

    // E-mail se předvyplní z obrazovky Přihlášení, aby ho uživatel nemusel psát znovu.
    // _email je samotné úložiště @State; tady se mu nastaví počáteční hodnota.
    init(email: String, path: Binding<[AuthRoute]>) {
        _email = State(initialValue: email)
        _path = path
    }

    var body: some View {
        AuthScreenLayout {
            VStack(spacing: 28) {
                if wasSent {
                    AuthIconHeader(
                        systemImage: "envelope",
                        title: "Zkontrolujte e-mail",
                        message: Text("Poslali jsme odkaz pro nastavení nového hesla na adresu\n")
                            + Text(email).fontWeight(.semibold).foregroundStyle(Color(.textPrimary))
                            + Text("\nOtevřete ho v tomto iPhonu.")
                    )
                } else {
                    AuthIconHeader(
                        systemImage: "key",
                        title: "Zapomenuté heslo",
                        message: Text("Zadejte e-mail k účtu. Pošleme vám odkaz pro nastavení nového hesla.")
                    )

                    VStack(alignment: .leading, spacing: 12) {
                        FormField(label: "E-mail", text: $email, prompt: "jan.novak@email.cz",
                                  icon: "envelope", isValid: email.isValidEmail)
                            .keyboardType(.emailAddress)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.send)
                            .focused($isEmailFocused)
                            .onSubmit { send() }

                        if let errorMessage {
                            FormErrorText(errorMessage)
                        }
                    }
                }
            }
        } actions: {
            if !wasSent {
                Button {
                    send()
                } label: {
                    if isSending {
                        ProgressView()
                            .tint(Color(.buttonOnPrimary))
                    } else {
                        Text("Poslat odkaz")
                    }
                }
                .buttonStyle(AppButtonStyle(.primary))
                .disabled(!email.isValidEmail || isSending)
            }
        } secondaryActions: {
            Button("Zpět na přihlášení") {
                path = [.signIn]
            }
            .buttonStyle(AppButtonStyle(.quiet))
        }
        .onChange(of: email) { errorMessage = nil }
    }

    private func send() {
        guard email.isValidEmail, !isSending else { return }
        isEmailFocused = false
        isSending = true
        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await account.sendPasswordReset(email: trimmedEmail)
                email = trimmedEmail
                withAnimation { wasSent = true }
            } catch {
                errorMessage = error.localizedDescription
            }
            isSending = false
        }
    }
}

#Preview {
    NavigationStack {
        ForgotPasswordView(email: "jan.novak@email.cz", path: .constant([]))
    }
    .environment(AccountService())
}
