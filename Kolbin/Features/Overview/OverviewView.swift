import SwiftUI

// Záložka Přehled. Zatím prázdná, obrazovka vznikne v kroku 4.1.
struct OverviewView: View {
    var body: some View {
        NavigationStack {
            ComingSoonView(title: "Přehled", systemImage: "house", step: "4.1")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.bgCanvas))
                .navigationTitle("Přehled")
        }
    }
}
