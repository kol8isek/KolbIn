import SwiftUI

// Obrazovka Přihlášení: e-mail a heslo. Otevírá se z obrazovky Úvod.
// Přihlášení s Apple (krok 1.3) a „Příště přes Face ID“ (krok 1.4) přibudou později.
struct SignInView: View {
    @Environment(AccountService.self) private var account
    @Binding var path: [AuthRoute]

    @State private var email = ""
    @State private var password = ""
    @State private var errorMessage: String?   // česká chyba pod polem Heslo, nebo nic
    @State private var isSigningIn = false      // právě probíhá přihlašování
    @FocusState private var focusedField: AuthField?

    // Tlačítko Přihlásit se jde stisknout, jen když má e-mail správný tvar a heslo není prázdné.
    private var canSignIn: Bool {
        email.isValidEmail && !password.isEmpty && !isSigningIn
    }

    var body: some View {
        AuthScreenLayout {
            VStack(alignment: .leading, spacing: 0) {
                AppLogo(size: 56)
                    .floatingShadow()
                    .padding(.bottom, 20)

                Text("Vítejte zpět")
                    .textStyle(.heading1)
                    .foregroundStyle(Color(.textPrimary))
                    .padding(.bottom, 8)

                Text("Přihlaste se ke svému účtu \(AppInfo.name).")
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .padding(.bottom, 28)

                VStack(alignment: .leading, spacing: 16) {
                    FormField(label: "E-mail", text: $email, prompt: "jan.novak@email.cz",
                              icon: "envelope", isValid: email.isValidEmail)
                        .keyboardType(.emailAddress)
                        // .username: iOS pozná přihlašovací jméno a nabídne uložená hesla z Klíčenky.
                        .textContentType(.username)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .focused($focusedField, equals: .email)
                        // Klávesa „Další“ přesune kurzor do pole Heslo.
                        .onSubmit { focusedField = .password }

                    FormField(label: "Heslo", text: $password, icon: "lock", isSecure: true)
                        .textContentType(.password)
                        .submitLabel(.go)
                        .focused($focusedField, equals: .password)
                        // Klávesa „Jdi“ rovnou přihlásí.
                        .onSubmit { signIn() }
                }

                if let errorMessage {
                    FormErrorText(errorMessage)
                        .padding(.top, 10)
                }

                Button("Zapomenuté heslo?") {
                    path.append(.forgotPassword(email: email.trimmingCharacters(in: .whitespaces)))
                }
                .buttonStyle(.plain)
                .textStyle(.textBold)
                .foregroundStyle(Color(.textBrand))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 12)
            }
        } actions: {
            Button {
                signIn()
            } label: {
                if isSigningIn {
                    ProgressView()
                        .tint(Color(.buttonOnPrimary))
                } else {
                    Text("Přihlásit se")
                }
            }
            .buttonStyle(AppButtonStyle(.primary))
            .disabled(!canSignIn)
        } secondaryActions: {
            HStack(spacing: 4) {
                Text("Nemáte účet?")
                    .foregroundStyle(Color(.textSecondary))
                Button("Vytvořit účet") {
                    path.append(.signUp)
                }
                .buttonStyle(.plain)
                .fontWeight(.semibold)
                .foregroundStyle(Color(.textBrand))
            }
            .textStyle(.textRegular)
        }
        // Jakmile uživatel začne psát znovu, stará chyba zmizí.
        .onChange(of: email) { errorMessage = nil }
        .onChange(of: password) { errorMessage = nil }
    }

    // Spustí přihlášení. Když se povede, aplikace se sama přepne na záložky
    // (služba pro účet dostane od knihovny událost signedIn).
    private func signIn() {
        guard canSignIn else { return }
        focusedField = nil       // schová klávesnici
        isSigningIn = true
        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        // Task spustí asynchronní přihlášení, aniž by zablokoval rozhraní.
        Task {
            do {
                try await account.signIn(email: trimmedEmail, password: password)
            } catch AccountError.emailNotConfirmed {
                // Účet existuje, ale e-mail nebyl ověřený: pošle se nový kód a otevře ověření.
                // Když se kód poslat nepodaří (např. před minutou už jeden odešel), obrazovka
                // ověření nabídne poslat ho znovu.
                try? await account.resendSignUpCode(email: trimmedEmail)
                path.append(.verifyEmail(email: trimmedEmail))
            } catch {
                errorMessage = error.localizedDescription
            }
            isSigningIn = false
        }
    }
}

#Preview("Světlý režim") {
    NavigationStack {
        SignInView(path: .constant([]))
    }
    .environment(AccountService())
}

#Preview("Tmavý režim") {
    NavigationStack {
        SignInView(path: .constant([]))
    }
    .environment(AccountService())
    .preferredColorScheme(.dark)
}
