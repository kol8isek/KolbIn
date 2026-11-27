import SwiftUI

// Obrazovka bez připojení: uživatel byl přihlášený, ale jeho krátkodobé přihlášení
// vypršelo a bez internetu ho nejde obnovit. Ve Figmě není, je složená ze stejných
// komponent jako obrazovka Nastavení zabezpečení (kolečko s ikonou, nadpis, text, tlačítko).
struct OfflineView: View {
    @Environment(AccountService.self) private var account
    // Zda právě probíhá nový pokus (tlačítko pak ukazuje točící se kolečko).
    @State private var isRetrying = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer()

            VStack(spacing: 24) {
                // Ikona v tmavě modrém kolečku se světlým lemem, jako ve Figmě u zabezpečení.
                Image(systemName: "wifi.slash")
                    .iconFont(size: 34, weight: .semibold)
                    .foregroundStyle(Color(.textOnBrand))
                    .frame(width: 92, height: 92)
                    .background(Color(.bgBrand), in: Circle())
                    .padding(20)
                    .background(Color(.bgBrandSoft), in: Circle())
                    .accessibilityHidden(true)

                VStack(spacing: 12) {
                    Text("Nejste připojeni k internetu")
                        .textStyle(.heading1)
                        .foregroundStyle(Color(.textPrimary))
                    Text("Přihlášení je potřeba ověřit na serveru. Připojte se k internetu a zkuste to znovu.")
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
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.bgCanvas))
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
