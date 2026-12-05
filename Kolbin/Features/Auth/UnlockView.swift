import SwiftUI

// Obrazovka Odemknutí: ukáže se v okně přes celou aplikaci (CoverWindow), když je zamčená
// (po spuštění a po návratu, když byla aplikace na pozadí déle než Zamknout po).
// Odemyká se Face ID, nebo PINem. Po pěti špatných PINech se uživatel odhlásí.
struct UnlockView: View {
    @Environment(AccountService.self) private var account
    @Environment(AppLockService.self) private var lock

    @State private var pin = ""
    @State private var message: String?
    // Zvýšením se tečky zatřesou (špatný PIN).
    @State private var shakes = 0
    @State private var isConfirmingForgotPIN = false

    var body: some View {
        // ViewThatFits použije první variantu, která se vejde na výšku.
        // Na malých iPhonech (SE) se vynechá logo a velké tlačítko Face ID.
        ViewThatFits(in: .vertical) {
            content(isCompact: false)
            content(isCompact: true)
        }
        .padding(.horizontal, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { BrandBackground() }
        // Face ID se nabídne samo, jen jednou po každém návratu do aplikace: isAppActive se
        // nemění, když je přes aplikaci systémové okno Face ID. Po jeho zrušení se proto
        // neukáže hned znovu.
        .onChange(of: lock.isAppActive, initial: true) { _, isActive in
            if isActive {
                Task { await lock.unlockWithBiometrics() }
            }
        }
        .alert("Zapomněli jste PIN?", isPresented: $isConfirmingForgotPIN) {
            Button("Odhlásit se", role: .destructive) {
                Task { await account.signOut() }
            }
            Button("Zrušit", role: .cancel) {}
        } message: {
            Text("Odhlásíme vás. Po přihlášení heslem si nastavíte nový PIN.")
        }
    }

    private func content(isCompact: Bool) -> some View {
        // Face ID se ukáže, jen když je zapnuté a telefon ho umí.
        let biometry = lock.isBiometricsEnabled ? lock.biometry : nil

        return VStack(spacing: 0) {
            if !isCompact {
                AppLogo(size: 68)
                    .padding(.bottom, 16)
            }

            Text("Vítejte zpět")
                .textStyle(.heading1)
                .accessibilityAddTraits(.isHeader)
            Text("Odemkněte svůj přehled investic")
                .textStyle(.textRegular)
                .opacity(0.85)
                .padding(.top, 4)

            if !isCompact, let biometry {
                Button {
                    Task { await lock.unlockWithBiometrics() }
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: biometry.icon)
                            .iconFont(size: 34, weight: .regular)
                            .frame(width: 72, height: 72)
                            .background(.white.opacity(0.12), in: Circle())
                        Text(biometry.name)
                            .textStyle(.descriptionBold)
                    }
                }
                .buttonStyle(PressableButtonStyle())
                .padding(.top, 24)
            }

            PINDots(filledCount: pin.count, style: .onBrand, shakes: shakes)
                .padding(.top, 20)

            // Místo pro hlášku je vyhrazené pořád, aby se klávesnice neposouvala.
            Text(message ?? " ")
                .textStyle(.descriptionBold)
                .multilineTextAlignment(.center)
                .padding(.top, 10)

            Spacer(minLength: 8)

            NumberPad(
                style: .onBrand,
                biometryIcon: biometry?.icon,
                biometryLabel: biometry?.name ?? "",
                onBiometry: { Task { await lock.unlockWithBiometrics() } },
                onDigit: addDigit,
                onDelete: deleteDigit
            )

            Button("Zapomněli jste PIN?") {
                isConfirmingForgotPIN = true
            }
            .textStyle(.textBold)
            .padding(.top, 12)
            .padding(.bottom, 4)
        }
        .foregroundStyle(.white)
        .padding(.top, 8)
    }

    private func addDigit(_ digit: Int) {
        guard pin.count < PINRecord.length else { return }
        message = nil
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
        switch lock.unlock(with: pin) {
        case .correct:
            // Služba aplikaci odemkla, kořenová obrazovka tuhle obrazovku schová.
            break
        case .wrong(let remainingAttempts):
            message = AppLockService.wrongPINMessage(remainingAttempts: remainingAttempts)
            shakes += 1
            pin = ""
        case .tooManyAttempts:
            // Služba připravila vysvětlení, které se ukáže na Úvodu.
            Task { await account.signOut() }
        }
    }
}

#Preview {
    UnlockView()
        .environment(AccountService())
        .environment(AppLockService())
        .preferredColorScheme(.dark)
}
