import SwiftUI

// Obrazovka Přihlášení: e-mail a heslo. Otevírá se z obrazovky Úvod.
// Přihlášení s Apple (krok 1.3) a „Příště přes Face ID“ (krok 1.4) přibudou později.
struct SignInView: View {
    @Environment(AccountService.self) private var account

    // Pole formuláře, do kterých jde psát – podle nich se přesouvá kurzor.
    private enum Field {
        case email, password
    }

    @State private var email = ""
    @State private var password = ""
    @State private var errorMessage: String?   // česká chyba pod polem Heslo, nebo nic
    @State private var isSigningIn = false      // právě probíhá přihlašování
    @FocusState private var focusedField: Field?

    // Tlačítko Přihlásit se jde stisknout, jen když má e-mail správný tvar a heslo není prázdné.
    private var canSignIn: Bool {
        email.isValidEmail && !password.isEmpty && !isSigningIn
    }

    var body: some View {
        // ScrollView: při velkém písmu nebo otevřené klávesnici jde obsahem posouvat.
        ScrollView {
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
                    Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.statusNegative))
                        .padding(.top, 10)
                }

                NavigationLink("Zapomenuté heslo?") {
                    AuthComingSoonView(title: "Obnova hesla", systemImage: "key")
                }
                .textStyle(.textBold)
                .foregroundStyle(Color(.textBrand))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.top, 12)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        // Tažením obsahu dolů se klávesnice schová.
        .scrollDismissesKeyboard(.interactively)
        // Tlačítko je přilepené dole; při otevřené klávesnici se posune nad ni.
        .safeAreaInset(edge: .bottom) {
            bottomActions
        }
        .background(Color(.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
        // Jakmile uživatel začne psát znovu, stará chyba zmizí.
        .onChange(of: email) { errorMessage = nil }
        .onChange(of: password) { errorMessage = nil }
    }

    private var bottomActions: some View {
        VStack(spacing: 12) {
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

            // Během psaní je místa nad klávesnicí málo, proto se tento řádek schová
            // a obě pole zůstanou vidět nad tlačítkem.
            if focusedField == nil {
                HStack(spacing: 4) {
                    Text("Nemáte účet?")
                        .foregroundStyle(Color(.textSecondary))
                    NavigationLink("Vytvořit účet") {
                        AuthComingSoonView(title: "Registrace", systemImage: "person.badge.plus")
                    }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color(.textBrand))
                }
                .textStyle(.textRegular)
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background(Color(.bgCanvas))
    }

    // Spustí přihlášení. Když se povede, aplikace se sama přepne na záložky
    // (služba pro účet dostane od knihovny událost signedIn).
    private func signIn() {
        guard canSignIn else { return }
        focusedField = nil       // schová klávesnici
        isSigningIn = true
        // Task spustí asynchronní přihlášení, aniž by zablokoval rozhraní.
        Task {
            do {
                try await account.signIn(
                    email: email.trimmingCharacters(in: .whitespaces),
                    password: password
                )
            } catch {
                errorMessage = error.localizedDescription
            }
            isSigningIn = false
        }
    }
}

// Dočasná obrazovka pro registraci a obnovu hesla, které přibudou v kroku 1.2.
struct AuthComingSoonView: View {
    let title: String
    let systemImage: String

    var body: some View {
        ComingSoonView(title: title, systemImage: systemImage, step: "1.2")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

#Preview("Světlý režim") {
    NavigationStack {
        SignInView()
    }
    .environment(AccountService())
}

#Preview("Tmavý režim") {
    NavigationStack {
        SignInView()
    }
    .environment(AccountService())
    .preferredColorScheme(.dark)
}
