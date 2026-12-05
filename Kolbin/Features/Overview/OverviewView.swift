import SwiftUI

// Záložka Přehled. Celá obrazovka vznikne v kroku 4.1, zatím je tu jen hledací pole
// pod nadpisem jako ve Figmě. Klepnutím na pole začne hledání: systém ukáže Zrušit
// a místo obsahu Přehledu se zobrazí výsledky hledání aktiv.
struct OverviewView: View {
    @State private var searchText = ""
    // Je hledání aktivní (pole má kurzor nebo jsou vidět výsledky)?
    @State private var isSearching = false

    var body: some View {
        NavigationStack {
            Group {
                if isSearching {
                    AssetSearchResultsView(query: searchText)
                } else {
                    ComingSoonView(title: "Přehled", systemImage: "house", step: "4.1")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            .navigationTitle("Přehled")
            // Systémové hledací pole. .always: pole je vidět pořád, i bez posunutí obrazovky.
            .searchable(text: $searchText,
                        isPresented: $isSearching,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Hledat akcie, ETF, kryptoměny…")
            // Tickery a ISINy by klávesnice opravovala a psala s velkým písmenem na začátku.
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            // Klepnutí na výsledek (NavigationLink(value:)) otevře Detail aktiva.
            .navigationDestination(for: Asset.self) { asset in
                AssetDetailView(asset: asset)
            }
        }
    }
}

#Preview {
    OverviewView()
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
}
