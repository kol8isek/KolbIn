import SwiftUI

// Záložka Sledované. Zatím prázdná, obrazovka vznikne v kroku 5.1.
struct WatchlistView: View {
    var body: some View {
        NavigationStack {
            ComingSoonView(title: "Sledované", systemImage: "star", step: "5.1")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.bgCanvas))
                .navigationTitle("Sledované")
        }
    }
}
