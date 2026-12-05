import SwiftUI

// Ověření PINem před smazáním účtu, aby účet nesmazal nikdo, kdo se dostal k odemčenému
// telefonu. Ve Figmě není, má stejné rozložení jako Vytvoření PINu. Špatné pokusy se
// počítají stejně jako na obrazovce Odemknutí: po pátém se uživatel odhlásí.
struct ConfirmPINView: View {
    let subtitle: String
    // Co se stane po zadání správného PINu.
    let onConfirmed: () -> Void

    @Environment(AccountService.self) private var account
    @Environment(AppLockService.self) private var lock
    @Environment(\.dismiss) private var dismiss

    @State private var pin = ""
    @State private var errorMessage: String?
    // Zvýšením se tečky zatřesou (špatný PIN).
    @State private var shakes = 0

    var body: some View {
        PINEntryLayout(title: "Zadejte PIN", subtitle: subtitle, filledCount: pin.count,
                       errorMessage: errorMessage, shakes: shakes,
                       onDigit: addDigit, onDelete: deleteDigit)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit") { dismiss() }
                }
            }
    }

    private func addDigit(_ digit: Int) {
        guard pin.count < PINRecord.length else { return }
        errorMessage = nil
        pin.append(String(digit))
        if pin.count == PINRecord.length {
            checkPIN()
        }
    }

    private func deleteDigit() {
        guard !pin.isEmpty else { return }
        pin.removeLast()
    }

    // Kontroluje se hned (bez pauzy), aby se při rychlém psaní žádná číslice neztratila.
    private func checkPIN() {
        switch lock.checkPIN(pin) {
        case .correct:
            dismiss()
            onConfirmed()
        case .wrong(let remainingAttempts):
            errorMessage = AppLockService.wrongPINMessage(remainingAttempts: remainingAttempts)
            shakes += 1
            pin = ""
        case .tooManyAttempts:
            // Služba připravila vysvětlení, které se ukáže na Úvodu.
            Task { await account.signOut() }
        }
    }
}

#Preview("Světlý režim") {
    NavigationStack {
        ConfirmPINView(subtitle: "Smazání účtu potvrďte PINem.") {}
    }
    .environment(AccountService())
    .environment(AppLockService())
}

#Preview("Tmavý režim") {
    NavigationStack {
        ConfirmPINView(subtitle: "Smazání účtu potvrďte PINem.") {}
    }
    .environment(AccountService())
    .environment(AppLockService())
    .preferredColorScheme(.dark)
}
