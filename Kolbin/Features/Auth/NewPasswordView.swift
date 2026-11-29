import SwiftUI

// Obrazovka Nové heslo: otevře se po klepnutí na odkaz pro obnovu hesla z e-mailu.
// Ve Figmě není, je složená ze stejných prvků jako Registrace a Zapomenuté heslo.
struct NewPasswordView: View {
    @Environment(AccountService.self) private var account

    @State private var password = ""
    @State private var confirmation = ""
    @State private var errorMessage: String?
    @State private var isSaving = false
    @FocusState private var focusedField: AuthField?

    private var canSave: Bool {
        PasswordStrength(password: password).meetsRequirements
            && confirmation == password
            && !isSaving
    }

    var body: some View {
        AuthScreenLayout {
            VStack(spacing: 28) {
                AuthIconHeader(
                    systemImage: "lock",
                    title: "Nové heslo",
                    message: Text("Zvolte si nové heslo ke svému účtu.")
                )

                VStack(alignment: .leading, spacing: 12) {
                    NewPasswordFields(password: $password, confirmation: $confirmation,
                                      focusedField: $focusedField) {
                        save()
                    }

                    if let errorMessage {
                        FormErrorText(errorMessage)
                    }
                }
            }
        } actions: {
            Button {
                save()
            } label: {
                if isSaving {
                    ProgressView()
                        .tint(Color(.buttonOnPrimary))
                } else {
                    Text("Uložit heslo")
                }
            }
            .buttonStyle(AppButtonStyle(.primary))
            .disabled(!canSave)
        } secondaryActions: {
            // Kdo si heslo měnit nechce, odhlásí se a vrátí na Úvod.
            Button("Zrušit") {
                Task { await account.signOut() }
            }
            .buttonStyle(AppButtonStyle(.quiet))
        }
        .onChange(of: password) { errorMessage = nil }
    }

    // Uloží heslo; služba pro účet pak aplikaci přepne na záložky.
    private func save() {
        guard canSave else { return }
        focusedField = nil
        isSaving = true
        Task {
            do {
                try await account.setNewPassword(password)
            } catch {
                errorMessage = error.localizedDescription
            }
            isSaving = false
        }
    }
}

#Preview {
    NewPasswordView()
        .environment(AccountService())
}
