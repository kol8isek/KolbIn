import SwiftUI

// Záložka Více. Zatím prázdná, obrazovka vznikne v kroku 7.1.
// Tlačítko Odhlásit se je tu dočasně, v kroku 7.1 se přesune do obrazovky Více.
struct MoreView: View {
    @Environment(AccountService.self) private var account

    var body: some View {
        NavigationStack {
            VStack(spacing: 24) {
                ComingSoonView(title: "Více", systemImage: "square.grid.2x2", step: "7.1")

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
