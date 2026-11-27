import SwiftUI

// Záložka Portfolia. Zatím prázdná, obrazovka vznikne v kroku 2.1.
struct PortfoliosView: View {
    var body: some View {
        NavigationStack {
            ComingSoonView(title: "Portfolia", systemImage: "briefcase", step: "2.1")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.bgCanvas))
                .navigationTitle("Portfolia")
        }
    }
}
