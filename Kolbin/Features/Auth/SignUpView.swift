import SwiftUI

// Obrazovka Registrace: e-mail, heslo s ukazatelem síly, potvrzení hesla a souhlas
// s podmínkami. Po odeslání server pošle na e-mail kód a otevře se Ověření e-mailu.
// Registrace přes Apple (krok 1.3) přibude později.
struct SignUpView: View {
    @Environment(AccountService.self) private var account
    @Binding var path: [AuthRoute]

    @State private var email = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var agreesToTerms = false
    @State private var errorMessage: String?
    @State private var isSubmitting = false
    @FocusState private var focusedField: AuthField?

    // Tlačítko Vytvořit účet jde stisknout, až je všechno vyplněné správně.
    private var canSubmit: Bool {
        email.isValidEmail
            && PasswordStrength(password: password).meetsRequirements
            && confirmation == password
            && agreesToTerms
            && !isSubmitting
    }

    var body: some View {
        AuthScreenLayout {
            VStack(alignment: .leading, spacing: 0) {
                Text("Vytvořte si účet")
                    .textStyle(.heading1)
                    .foregroundStyle(Color(.textPrimary))
                    .padding(.bottom, 8)

                Text("Jeden účet pro všechny vaše investice a brokery.")
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .padding(.bottom, 28)

                VStack(alignment: .leading, spacing: 16) {
                    FormField(label: "E-mail", text: $email, prompt: "jan.novak@email.cz",
                              icon: "envelope", isValid: email.isValidEmail)
                        .keyboardType(.emailAddress)
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focusedField, equals: .email)
                        .onSubmit { focusedField = .password }

                    NewPasswordFields(password: $password, confirmation: $confirmation,
                                      focusedField: $focusedField) {
                        focusedField = nil
                    }

                    termsToggle
                        .padding(.top, 4)

                    if let errorMessage {
                        FormErrorText(errorMessage)
                    }
                }
            }
        } actions: {
            Button {
                submit()
            } label: {
                if isSubmitting {
                    ProgressView()
                        .tint(Color(.buttonOnPrimary))
                } else {
                    Text("Vytvořit účet")
                }
            }
            .buttonStyle(AppButtonStyle(.primary))
            .disabled(!canSubmit)
        } secondaryActions: {
            HStack(spacing: 4) {
                Text("Už máte účet?")
                    .foregroundStyle(Color(.textSecondary))
                Button("Přihlásit se") { openSignIn() }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(.textBrand))
                    .buttonStyle(.plain)
            }
            .textStyle(.textRegular)
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Přihlásit se") { openSignIn() }
                    .fontWeight(.semibold)
                    .tint(Color(.textBrand))
            }
        }
        .onChange(of: email) { errorMessage = nil }
        .onChange(of: password) { errorMessage = nil }
    }

    // Souhlas s podmínkami. Odkazy v textu jsou zapsané jako v Markdownu: [text](adresa).
    // Adresy „podminky“ a „zasady“ nejsou skutečné webové stránky – zachytí je openURL
    // a otevřou dočasnou obrazovku, dokud dokumenty nevzniknou (krok 8).
    private var termsToggle: some View {
        Toggle(isOn: $agreesToTerms) {
            Text("Souhlasím s [podmínkami používání](podminky) a [zásadami ochrany soukromí](zasady).")
                .textStyle(.descriptionRegular)
                .foregroundStyle(Color(.textSecondary))
                .tint(Color(.textBrand))
                .environment(\.openURL, OpenURLAction { url in
                    let title = url.absoluteString == "podminky" ? "Podmínky používání" : "Zásady ochrany soukromí"
                    path.append(.document(title: title))
                    return .handled
                })
        }
        .toggleStyle(CheckboxToggleStyle())
    }

    // Otevře Přihlášení místo všech dosud otevřených obrazovek (aby se nevršily na sebe).
    private func openSignIn() {
        path = [.signIn]
    }

    // Založí účet a otevře obrazovku pro zadání kódu z e-mailu.
    private func submit() {
        guard canSubmit else { return }
        focusedField = nil
        isSubmitting = true
        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                try await account.signUp(email: trimmedEmail, password: password)
                path.append(.verifyEmail(email: trimmedEmail))
            } catch {
                errorMessage = error.localizedDescription
            }
            isSubmitting = false
        }
    }
}

#Preview("Světlý režim") {
    NavigationStack {
        SignUpView(path: .constant([]))
    }
    .environment(AccountService())
}

#Preview("Tmavý režim") {
    NavigationStack {
        SignUpView(path: .constant([]))
    }
    .environment(AccountService())
    .preferredColorScheme(.dark)
}
