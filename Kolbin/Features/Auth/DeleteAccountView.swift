import SwiftUI

// Obrazovka Smazat účet. Ve Figmě není, je složená ze stejných komponent jako
// Nastavení zabezpečení. App Store vyžaduje, aby šel účet smazat přímo v aplikaci
// i se všemi daty. Dočasně se otevírá z Více (v kroku 7.1 se přesune).
// Smazání se po potvrzení ověří přes Face ID, nebo PINem, aby účet nesmazal nikdo,
// kdo se dostal k odemčenému telefonu.
struct DeleteAccountView: View {
    @Environment(AccountService.self) private var account
    @Environment(AppLockService.self) private var lock

    @State private var isConfirming = false
    @State private var isEnteringPIN = false
    @State private var isDeleting = false
    @State private var errorMessage: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                AuthIconHeader(
                    systemImage: "person.crop.circle.badge.xmark",
                    title: "Smazat účet",
                    message: Text("Smažeme váš účet i všechno, co je v něm uložené. Smazání nejde vrátit.")
                )

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Co se smaže")
                    deletedDataCard
                }

                if let errorMessage {
                    FormErrorText(errorMessage)
                }
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom) {
            Button {
                isConfirming = true
            } label: {
                if isDeleting {
                    ProgressView()
                        .tint(Color(.statusNegative))
                } else {
                    Label("Smazat účet", systemImage: "trash")
                }
            }
            .buttonStyle(AppButtonStyle(.destructive))
            .disabled(isDeleting)
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(Color(.bgCanvas))
        }
        .background(Color(.bgCanvas))
        .navigationTitle("Smazat účet")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Opravdu smazat účet?", isPresented: $isConfirming) {
            Button("Smazat účet", role: .destructive) {
                Task { await verifyOwner() }
            }
            Button("Zrušit", role: .cancel) {}
        } message: {
            Text("Účet a všechna jeho data zmizí natrvalo.")
        }
        .sheet(isPresented: $isEnteringPIN) {
            NavigationStack {
                ConfirmPINView(subtitle: "Smazání účtu potvrďte PINem.") {
                    Task { await deleteAccount() }
                }
            }
        }
    }

    // Přehled dat, která se smažou. Odpovídá tabulkám uživatele v databázi.
    private var deletedDataCard: some View {
        Card(padding: 0, spacing: 0) {
            SettingsRow(icon: "person.crop.circle", title: "Účet, e-mail a heslo", accessory: .none)
            RowDivider(leading: 62)
            SettingsRow(icon: "briefcase", title: "Portfolia a transakce", accessory: .none)
            RowDivider(leading: 62)
            SettingsRow(icon: "star", title: "Sledované a cenová upozornění", accessory: .none)
            RowDivider(leading: 62)
            SettingsRow(icon: "square.and.arrow.down", title: "Profily importu a propojení s brokery", accessory: .none)
        }
    }

    // Nejdřív Face ID (když ho uživatel používá). Když ho nemá zapnuté nebo ověření
    // zruší, smazání potvrdí PINem.
    private func verifyOwner() async {
        if await lock.confirmWithBiometrics(reason: "Potvrzení smazání účtu") {
            await deleteAccount()
        } else {
            isEnteringPIN = true
        }
    }

    private func deleteAccount() async {
        isDeleting = true
        errorMessage = nil
        do {
            // Po smazání se uživatel odhlásí a kořenová obrazovka ukáže Úvod.
            try await account.deleteAccount()
        } catch {
            errorMessage = error.localizedDescription
            isDeleting = false
        }
    }
}

#Preview("Světlý režim") {
    NavigationStack {
        DeleteAccountView()
    }
    .environment(AccountService())
    .environment(AppLockService())
}

#Preview("Tmavý režim") {
    NavigationStack {
        DeleteAccountView()
    }
    .environment(AccountService())
    .environment(AppLockService())
    .preferredColorScheme(.dark)
}
