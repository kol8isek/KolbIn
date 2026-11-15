import SwiftUI
import Supabase

// DOČASNÁ testovací obrazovka. Ověřuje dvě věci:
//   1. aplikace se umí přihlásit k serveru (e-mail a heslo testovacího účtu),
//   2. přihlášený uživatel přečte tabulku broker (tedy že na serveru proběhl
//      skript 001 a pravidla RLS pustí přihlášeného ke čtení).
// V kroku 1.1 ji nahradí skutečné obrazovky Úvod a Přihlášení a tento soubor se smaže.
struct ContentView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var message = "Nepřihlášen"
    @State private var isLoading = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Testovací účet") {
                    TextField("E-mail", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Heslo", text: $password)
                }

                Section {
                    Button("Přihlásit") {
                        // Task spustí asynchronní funkci, aniž by zablokoval rozhraní.
                        Task { await signIn() }
                    }
                    .disabled(isLoading || email.isEmpty || password.isEmpty)

                    Button("Odhlásit", role: .destructive) {
                        Task { await signOut() }
                    }
                    .disabled(isLoading)
                }

                Section("Stav") {
                    if isLoading {
                        ProgressView()
                    }
                    Text(message)
                }
            }
            .navigationTitle("Test přihlášení")
        }
    }

    // Přihlásí uživatele a hned zkusí přečíst číselník brokerů.
    private func signIn() async {
        isLoading = true
        // defer se provede vždy na konci funkce, i když skončí chybou.
        defer { isLoading = false }

        do {
            let session = try await supabase.auth.signIn(email: email, password: password)
            let userEmail = session.user.email ?? "bez e-mailu"

            // Dotaz na server: z tabulky broker chceme jen sloupec name.
            let brokers: [BrokerName] = try await supabase
                .from("broker")
                .select("name")
                .execute()
                .value

            message = "Přihlášen: \(userEmail)\nBrokerů v databázi: \(brokers.count)"
        } catch {
            // Chyba nesmí shodit aplikaci, jen ji vypíšeme.
            message = "Nepovedlo se: \(error.localizedDescription)"
        }
    }

    private func signOut() async {
        isLoading = true
        defer { isLoading = false }

        do {
            try await supabase.auth.signOut()
            message = "Odhlášen"
        } catch {
            message = "Odhlášení se nepovedlo: \(error.localizedDescription)"
        }
    }
}

// Jeden řádek odpovědi serveru – z tabulky broker čteme jen název.
private struct BrokerName: Decodable {
    let name: String
}

#Preview {
    ContentView()
}
