import SwiftUI

// Obrazovka Vytvoření PINu. Uživatel zadá šest číslic a pro kontrolu je zopakuje.
// Když se obě zadání shodují, PIN se uloží (jen jako hash, viz PINRecord).
// Při změně PINu z Více musí uživatel nejdřív zadat ten současný.
struct CreatePINView: View {
    // true = první nastavení po přihlášení, false = změna PINu z Více.
    let isOnboarding: Bool
    // Zapnout po vytvoření PINu i Face ID (volba z Nastavení zabezpečení).
    let enablesBiometrics: Bool

    @Environment(AccountService.self) private var account
    @Environment(AppLockService.self) private var lock
    @Environment(\.dismiss) private var dismiss

    // Právě zadávané číslice.
    @State private var pin = ""
    // Při změně PINu: zadal už uživatel správně ten současný?
    @State private var isCurrentPINVerified = false
    // První zadání nového PINu. nil = uživatel PIN zadává poprvé, jinak ho opakuje.
    @State private var firstPIN: String?
    @State private var errorMessage: String?
    // Zvýšením se tečky zatřesou (PINy se neshodují).
    @State private var shakes = 0
    @State private var isSaving = false

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                Text(title)
                    .textStyle(.heading1)
                    .foregroundStyle(Color(.textPrimary))
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .multilineTextAlignment(.center)
            }
            .padding(.top, 16)

            PINDots(filledCount: pin.count, shakes: shakes)
                .padding(.top, 40)

            // Místo pro chybu je vyhrazené pořád, aby se klávesnice neposouvala.
            Group {
                if let errorMessage {
                    FormErrorText(errorMessage)
                        .fixedSize()
                } else {
                    Text(" ").textStyle(.descriptionRegular)
                }
            }
            .padding(.top, 16)

            Spacer(minLength: 16)

            NumberPad(onDigit: addDigit, onDelete: deleteDigit)
                .padding(.bottom, 16)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isOnboarding {
                ToolbarItem(placement: .principal) {
                    StepProgress(count: 3, current: 2)
                }
            }
        }
    }

    // Při změně z Více se nejdřív ověřuje současný PIN. Při prvním nastavení žádný není.
    private var needsCurrentPIN: Bool {
        !isOnboarding && !isCurrentPINVerified
    }

    private var title: String {
        if needsCurrentPIN {
            return "Zadejte současný PIN"
        }
        if firstPIN != nil {
            return "Zopakujte PIN"
        }
        return isOnboarding ? "Vytvořte si PIN" : "Zvolte nový PIN"
    }

    private var subtitle: String {
        if needsCurrentPIN {
            return "Než si zvolíte nový, ověříme, že jste to opravdu vy."
        }
        if firstPIN != nil {
            return "Pro kontrolu zadejte stejný PIN ještě jednou."
        }
        if let biometry = lock.biometry {
            return "Šest číslic. Použijete ho, když \(biometry.name) nebude k dispozici."
        }
        return "Šest číslic, kterými budete aplikaci odemykat."
    }

    private func addDigit(_ digit: Int) {
        guard pin.count < PINRecord.length, !isSaving else { return }
        errorMessage = nil
        pin.append(String(digit))
        if pin.count == PINRecord.length {
            finishEntry()
        }
    }

    private func deleteDigit() {
        guard !pin.isEmpty, !isSaving else { return }
        pin.removeLast()
    }

    // Zadáno všech šest číslic: současný PIN, první zadání nového, nebo kontrola shody.
    // Kontroluje se hned (bez pauzy), aby se při rychlém psaní žádná číslice neztratila.
    private func finishEntry() {
        if needsCurrentPIN {
            verifyCurrentPIN()
            return
        }

        guard let firstPIN else {
            // První zadání: zapamatovat a nechat PIN zopakovat.
            self.firstPIN = pin
            pin = ""
            return
        }

        if pin == firstPIN {
            isSaving = true
            Task { await save(pin) }
        } else {
            errorMessage = "PINy se neshodují. Zvolte PIN znovu."
            shakes += 1
            self.firstPIN = nil
            pin = ""
        }
    }

    // Ověří současný PIN, aby ho nemohl změnit někdo, kdo se dostal k odemčenému
    // telefonu. Špatné pokusy se počítají stejně jako na obrazovce Odemknutí.
    private func verifyCurrentPIN() {
        switch lock.checkPIN(pin) {
        case .correct:
            isCurrentPINVerified = true
            pin = ""
        case .wrong(let remainingAttempts):
            errorMessage = AppLockService.wrongPINMessage(remainingAttempts: remainingAttempts)
            shakes += 1
            pin = ""
        case .tooManyAttempts:
            // Služba připravila vysvětlení, které se ukáže na Úvodu.
            Task { await account.signOut() }
        }
    }

    private func save(_ newPIN: String) async {
        // Face ID se zapne ještě před uložením PINu: hned po uložení kořenová
        // obrazovka přepne na záložky a systémové okno Face ID by se ukázalo až nad nimi.
        if enablesBiometrics {
            await lock.setBiometricsEnabled(true)
        }
        do {
            try lock.setPIN(newPIN)
            // Při změně z Více se vrátí zpátky na Zabezpečení. Při prvním nastavení
            // tuhle obrazovku nahradí záložky samy.
            if !isOnboarding {
                dismiss()
            }
        } catch {
            errorMessage = "PIN se nepodařilo uložit. Zkuste to prosím znovu."
            firstPIN = nil
            pin = ""
            isSaving = false
        }
    }
}

#Preview("Světlý režim") {
    NavigationStack {
        CreatePINView(isOnboarding: true, enablesBiometrics: false)
    }
    .environment(AccountService())
    .environment(AppLockService())
}

#Preview("Změna PINu · tmavý") {
    NavigationStack {
        CreatePINView(isOnboarding: false, enablesBiometrics: false)
    }
    .environment(AccountService())
    .environment(AppLockService())
    .preferredColorScheme(.dark)
}
