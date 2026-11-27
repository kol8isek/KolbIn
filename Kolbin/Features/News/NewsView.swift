import SwiftUI

// Záložka Novinky. Zatím prázdná, obrazovka vznikne v kroku 6.1.
struct NewsView: View {
    var body: some View {
        NavigationStack {
            ComingSoonView(title: "Novinky", systemImage: "newspaper", step: "6.1")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.bgCanvas))
                .navigationTitle("Novinky")
        }
    }
}
