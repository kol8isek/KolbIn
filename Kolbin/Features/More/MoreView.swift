import SwiftUI

// Záložka Více. Zatím prázdná, obrazovka vznikne v kroku 7.1.
// Řádky Zabezpečení a Smazat účet a tlačítko Odhlásit se jsou tu dočasně, v kroku 7.1
// se přesunou do obrazovky Více.
struct MoreView: View {
    @Environment(AccountService.self) private var account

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
                    Task {
                        await account.signOut()
                    }
                }
                .buttonStyle(AppButtonStyle(.secondary))
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.bottom, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle("Více")
        }
    }
}
