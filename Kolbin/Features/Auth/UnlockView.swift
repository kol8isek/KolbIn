import SwiftUI

// Obrazovka Odemknutí: ukáže se přes záložky, když je aplikace zamčená
// (po spuštění a po návratu, když byla aplikace na pozadí déle než Zamknout po).
// Odemyká se Face ID, nebo PINem. Po pěti špatných PINech se uživatel odhlásí.
struct UnlockView: View {
    @Environment(AccountService.self) private var account
    @Environment(AppLockService.self) private var lock
    // Fáze aplikace: active = na obrazovce, background = na pozadí.
    @Environment(\.scenePhase) private var scenePhase

    @State private var pin = ""
    @State private var message: String?
    // Zvýšením se tečky zatřesou (špatný PIN).
    @State private var shakes = 0
    // Face ID se nabídne samo jen jednou po každém návratu do aplikace.
    // Kdyby se nabízelo pořád, po zrušení systémového okna by se hned ukázalo znovu.
    @State private var didOfferBiometrics = false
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
        // Tmavý režim po dobu zamčení: bílé písmo ve stavovém řádku a tmavá
        // systémová okna, která se na modrém pozadí hodí víc.
        .preferredColorScheme(.dark)
        .onAppear {
            if scenePhase == .active {
                offerBiometrics()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background {
                didOfferBiometrics = false
            } else if phase == .active {
                offerBiometrics()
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

    // Nabídne Face ID samo, aby uživatel nemusel klepat (jen jednou po návratu).
    private func offerBiometrics() {
        guard !didOfferBiometrics, lock.isBiometricsEnabled else { return }
        didOfferBiometrics = true
        Task { await lock.unlockWithBiometrics() }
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
}
