import SwiftUI

// Záložka Více. Zatím prázdná, obrazovka vznikne v kroku 7.1.
// Řádky Zabezpečení a Smazat účet a tlačítko Odhlásit se jsou tu dočasně, v kroku 7.1
// se přesunou do obrazovky Více.
struct MoreView: View {
    @Environment(AccountService.self) private var account

    // Odhlášení se potvrzuje, aby se uživatel neodhlásil omylem.
    @State private var isConfirmingSignOut = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ComingSoonView(title: "Více", systemImage: "square.grid.2x2", step: "7.1")

                Card(padding: 0, spacing: 0) {
                    NavigationLink {
                        SecuritySetupView(isOnboarding: false)
                    } label: {
                        SettingsRow(icon: "lock.shield", title: "Zabezpečení")
                    }
                    .buttonStyle(PressableButtonStyle())
                    RowDivider(leading: 62)
                    NavigationLink {
                        DeleteAccountView()
                    } label: {
                        SettingsRow(icon: "person.crop.circle.badge.xmark", title: "Smazat účet")
                    }
                    .buttonStyle(PressableButtonStyle())
                }

                Button("Odhlásit se", role: .destructive) {
                    isConfirmingSignOut = true
                }
                .buttonStyle(AppButtonStyle(.secondary))
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle("Více")
            .alert("Odhlásit se?", isPresented: $isConfirmingSignOut) {
                Button("Odhlásit se", role: .destructive) {
                    Task {
                        await account.signOut()
                    }
                }
                Button("Zrušit", role: .cancel) {}
            } message: {
                Text("Z telefonu se smaže i PIN a nastavení zámku. Pro další přihlášení budete potřebovat e-mail a heslo.")
            }
        }
    }
}
