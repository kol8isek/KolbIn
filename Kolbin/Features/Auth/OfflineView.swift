import SwiftUI

// Obrazovka bez připojení k serveru: uživatel byl přihlášený, ale jeho krátkodobé přihlášení
// vypršelo a teď ho nejde obnovit (chybí internet, nebo má server poruchu). Ve Figmě není,
// je složená ze stejných komponent jako obrazovka Nastavení zabezpečení.
struct OfflineView: View {
    @Environment(AccountService.self) private var account
    // Zda právě probíhá nový pokus (tlačítko pak ukazuje točící se kolečko).
    @State private var isRetrying = false
    // Odhlášení se potvrzuje stejně jako ve Více.
    @State private var isConfirmingSignOut = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                IconBadge(systemImage: "wifi.slash")

                VStack(spacing: 12) {
                    Text("Nejde se připojit k serveru")
                        .textStyle(.heading1)
                        .foregroundStyle(Color(.textPrimary))
                    Text("Přihlášení je potřeba ověřit na serveru. Zkontrolujte připojení k internetu a za chvíli to zkuste znovu.")
                        .textStyle(.textRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
                .multilineTextAlignment(.center)
            }

            Spacer()

            Button {
                // Task spustí asynchronní pokus, aniž by zablokoval rozhraní.
                Task {
                    isRetrying = true
                    await account.retry()
                    isRetrying = false
                }
            } label: {
                if isRetrying {
                    ProgressView()
                        .tint(Color(.buttonOnPrimary))
                } else {
                    Text("Zkusit znovu")
                }
            }
            .buttonStyle(AppButtonStyle(.primary))
            .disabled(isRetrying)

            // Cesta ven, kdyby přihlášení obnovit nešlo vůbec.
            Button("Odhlásit se") {
                isConfirmingSignOut = true
            }
            .buttonStyle(AppButtonStyle(.quiet))
            .disabled(isRetrying)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.bgCanvas))
        .alert("Odhlásit se?", isPresented: $isConfirmingSignOut) {
            Button("Odhlásit se", role: .destructive) {
                Task { await account.signOut() }
            }
            Button("Zrušit", role: .cancel) {}
        } message: {
            Text("Z telefonu se smaže i PIN a nastavení zámku. Pro další přihlášení budete potřebovat internet, e-mail a heslo.")
        }
    }
}

#Preview("Světlý režim") {
    OfflineView()
        .environment(AccountService())
}

#Preview("Tmavý režim") {
    OfflineView()
        .environment(AccountService())
        .preferredColorScheme(.dark)
}
