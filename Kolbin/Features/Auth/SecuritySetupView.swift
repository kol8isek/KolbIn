import SwiftUI

// Obrazovka Nastavení zabezpečení („Zamkněte si portfolio“).
// Zámek je povinný: po přihlášení se ukáže, dokud si uživatel v tomhle telefonu
// nenastaví PIN. Dočasně ji jde otevřít i z Více, kde jde změnit PIN, Face ID
// a dobu zamknutí (v kroku 7.1 se přesune na správné místo).
struct SecuritySetupView: View {
    // true = první nastavení po přihlášení, false = změna nastavení z Více.
    let isOnboarding: Bool

    @Environment(AccountService.self) private var account
    @Environment(AppLockService.self) private var lock

    // Volba Face ID při prvním nastavení. Zapne se až po vytvoření PINu.
    @State private var wantsBiometrics = true
    @State private var isCreatingPIN = false
    @State private var isConfirmingSignOut = false

    var body: some View {
        // Biometrie se zjistí jednou za překreslení (dotaz do systému).
        let biometry = lock.biometry
        // Čím je aplikace chráněná, do textu pod nadpisem („Face ID a PIN“, nebo jen „PIN“).
        let lockMethods = biometry.map { "\($0.name) a PIN" } ?? "PIN"

        ScrollView {
            VStack(spacing: 28) {
                AuthIconHeader(
                    systemImage: "checkmark.shield",
                    title: "Zamkněte si portfolio",
                    message: Text("Kromě hesla k účtu chrání přístup v telefonu \(lockMethods). K vašim číslům se nikdo cizí nedostane.")
                )
                settingsCard(biometry: biometry)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 16)
        }
        .safeAreaInset(edge: .bottom) {
            Button(isOnboarding ? "Nastavit PIN" : "Změnit PIN") {
                isCreatingPIN = true
            }
            .buttonStyle(AppButtonStyle(.primary))
            .padding(.horizontal, 24)
            .padding(.vertical, 8)
            .background(Color(.bgCanvas))
        }
        .background(Color(.bgCanvas))
        .navigationTitle(isOnboarding ? "" : "Zabezpečení")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isOnboarding {
                // Při prvním nastavení nahoře ukazatel kroků a místo Zpět odhlášení:
                // bez PINu se do aplikace nejde, tak jediná cesta zpátky je odhlásit se.
                ToolbarItem(placement: .principal) {
                    StepProgress(count: 3, current: 1)
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        isConfirmingSignOut = true
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .accessibilityLabel("Odhlásit se")
                }
            }
        }
        .navigationDestination(isPresented: $isCreatingPIN) {
            CreatePINView(
                isOnboarding: isOnboarding,
                enablesBiometrics: isOnboarding && wantsBiometrics && biometry != nil
            )
        }
        .alert("Odhlásit se?", isPresented: $isConfirmingSignOut) {
            Button("Odhlásit se", role: .destructive) {
                Task { await account.signOut() }
            }
            Button("Zrušit", role: .cancel) {}
        } message: {
            Text("Bez PINu nejde aplikaci používat. Přihlásit se můžete kdykoli znovu.")
        }
    }

    private func settingsCard(biometry: AppLockService.Biometry?) -> some View {
        Card(padding: 0, spacing: 0) {
            if let biometry {
                SettingsRow(
                    icon: biometry.icon,
                    title: biometry.name,
                    subtitle: biometry.icon == "touchid" ? "Odemknutí otiskem prstu" : "Odemknutí jedním pohledem",
                    accessory: .toggle(biometricsBinding)
                )
                RowDivider(leading: 68)
            }

            SettingsRow(
                icon: "lock",
                title: "PIN kód",
                subtitle: "6 číslic jako záloha",
                accessory: .badge("Povinné", .neutral)
            )
            RowDivider(leading: 68)

            // Menu s výběrem: klepnutím na řádek se ukáže nabídka dob, vybraná má fajfku.
            Menu {
                Picker("Zamknout po", selection: Bindable(lock).lockDelay) {
                    ForEach(AppLockService.LockDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                }
            } label: {
                SettingsRow(
                    icon: "clock",
                    title: "Zamknout po",
                    subtitle: "Při odchodu z aplikace",
                    accessory: .chevron(value: lock.lockDelay.title)
                )
            }
        }
    }

    // Přepínač Face ID. Při prvním nastavení jen zapamatuje volbu, v nastavení
    // z Více ji rovnou použije (zapnutí se ověří obličejem, viz AppLockService).
    private var biometricsBinding: Binding<Bool> {
        if isOnboarding {
            return $wantsBiometrics
        }
        return Binding(
            get: { lock.isBiometricsEnabled },
            set: { isOn in
                Task { await lock.setBiometricsEnabled(isOn) }
            }
        )
    }
}

#Preview("První nastavení") {
    NavigationStack {
        SecuritySetupView(isOnboarding: true)
    }
    .environment(AccountService())
    .environment(AppLockService())
}

#Preview("Z Více · tmavý") {
    NavigationStack {
        SecuritySetupView(isOnboarding: false)
    }
    .environment(AccountService())
    .environment(AppLockService())
    .preferredColorScheme(.dark)
}
