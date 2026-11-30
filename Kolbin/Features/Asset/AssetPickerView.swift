import SwiftUI

// Výběr aktiva pro Novou transakci. Stejné hledání jako na Přehledu, jen v okně (sheet):
// klepnutí na výsledek aktivum vybere a okno zavře.
struct AssetPickerView: View {
    let onSelect: (Asset) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var searchText = ""
    // Hledací pole je po otevření okna rovnou aktivní, aby šlo hned psát.
    @State private var isSearchActive = true

    var body: some View {
        NavigationStack {
            AssetSearchResultsView(query: searchText) { asset in
                onSelect(asset)
                dismiss()
            }
            .navigationTitle("Vybrat aktivum")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText,
                        isPresented: $isSearchActive,
                        placement: .navigationBarDrawer(displayMode: .always),
                        prompt: "Název, ticker nebo ISIN")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Zrušit") {
                        dismiss()
                    }
                }
            }
        }
    }
}
