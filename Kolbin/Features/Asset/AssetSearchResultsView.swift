import SwiftUI

// Výsledky hledání aktiv. Ukazuje je Přehled, když uživatel píše do hledacího pole.
// Hledá se až chvíli po posledním napsaném znaku, aby při psaní neodcházel dotaz
// na každé písmeno. Ve Figmě jsou ve výsledcích i ceny, transakce, novinky
// a rychlé akce – ty přibudou v dalších krocích.
struct AssetSearchResultsView: View {
    // Text z hledacího pole.
    let query: String
    // Výběr aktiva (Nová transakce): klepnutí na výsledek zavolá onSelect.
    // Bez něj (Přehled) klepnutí otevře Detail aktiva.
    var onSelect: ((Asset) -> Void)? = nil

    @State private var results: [Asset] = []
    // Text, ke kterému patří results. Podle něj se v názvech zvýrazňuje shoda.
    @State private var searchedText: String?
    @State private var errorMessage: String?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            // .task(id:) se spustí znovu po každé změně textu a předchozí hledání zruší.
            .task(id: query) {
                await search(after: .milliseconds(300))
            }
    }

    // Nápověda, chyba, „nic nenalezeno“, nebo seznam výsledků.
    @ViewBuilder private var content: some View {
        if AssetService.searchText(from: query) == nil {
            ContentUnavailableView {
                Label("Hledejte aktiva", systemImage: "magnifyingglass")
            } description: {
                Text("Zadejte název, ticker nebo ISIN, třeba Apple, AAPL nebo US0378331005.")
            }
        } else if let errorMessage {
            ContentUnavailableView {
                Label("Výsledky se nepodařilo načíst", systemImage: "exclamationmark.triangle")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("Zkusit znovu") {
                    Task { await search(after: .zero) }
                }
                .buttonStyle(AppButtonStyle(.secondary))
                .frame(maxWidth: 240)
            }
        } else if let searchedText {
            if results.isEmpty {
                // Systémové „Žádné výsledky pro …“.
                ContentUnavailableView.search(text: searchedText)
            } else {
                list(searchedText: searchedText)
            }
        } else {
            ProgressView()
        }
    }

    private func list(searchedText: String) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Aktiva")
                    .textStyle(.smallBold)
                    .textCase(.uppercase)
                    .foregroundStyle(Color(.textSecondary))
                    .padding(.leading, 4)
                    .accessibilityAddTraits(.isHeader)

                Card(padding: 0, spacing: 0) {
                    ForEach(results) { asset in
                        if let onSelect {
                            Button {
                                onSelect(asset)
                            } label: {
                                AssetSearchRow(asset: asset, searchedText: searchedText)
                            }
                            .buttonStyle(PressableButtonStyle())
                        } else {
                            // Klepnutí otevře Detail aktiva (navigationDestination je v Přehledu).
                            NavigationLink(value: asset) {
                                AssetSearchRow(asset: asset, searchedText: searchedText)
                            }
                            .buttonStyle(PressableButtonStyle())
                        }

                        if asset.id != results.last?.id {
                            RowDivider(leading: 72)
                        }
                    }
                }
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, 16)
        }
        // Posunutím seznamu se schová klávesnice, aby byly vidět další výsledky.
        .scrollDismissesKeyboard(.immediately)
    }

    // Počká delay a pak hledá. Když uživatel mezitím napíše další znak, .task(id:)
    // tuhle úlohu zruší a začne novou – dotaz tak odejde až po dopsání.
    private func search(after delay: Duration) async {
        guard let text = AssetService.searchText(from: query) else {
            results = []
            searchedText = nil
            errorMessage = nil
            return
        }

        try? await Task.sleep(for: delay)
        guard !Task.isCancelled else { return }

        do {
            let found = try await AssetService.search(text)
            guard !Task.isCancelled else { return }
            results = found
            searchedText = text
            errorMessage = nil
        } catch {
            // Zrušené hledání (uživatel mezitím psal dál) není chyba.
            guard !Task.isCancelled else { return }
            errorMessage = error.localizedDescription
        }
    }
}

// Řádek s nalezeným aktivem: logo se zkratkou, název se zvýrazněnou shodou
// a pod ním ticker a typ. Cena a změna přibudou v kroku 3.2.
struct AssetSearchRow: View {
    let asset: Asset
    let searchedText: String

    var body: some View {
        HStack(spacing: 12) {
            AssetLogo(ticker: asset.displaySymbol)

            VStack(alignment: .leading, spacing: 2) {
                // Názvy ETF bývají dlouhé a liší se až na konci, proto dva řádky.
                Text(Self.highlighted(asset.name, matching: searchedText))
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(2)
                Text(Self.details(for: asset, searchedText: searchedText))
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        // Celý řádek reaguje na klepnutí, i mezera vpravo.
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // Druhý řádek: ticker a typ („AAPL · Akcie“). Když se aktivum našlo podle ISINu,
    // je místo typu ISIN, aby bylo vidět, proč se našlo („EUNL · IE00B4L5Y983“).
    static func details(for asset: Asset, searchedText: String) -> String {
        if let isin = asset.isin, isin.lowercased().hasPrefix(searchedText.lowercased()) {
            return "\(asset.displaySymbol) · \(isin)"
        }
        return "\(asset.displaySymbol) · \(asset.assetType.title)"
    }

    // Název, ve kterém je hledaný text obarvený barvou značky (jako ve Figmě).
    // Velká a malá písmena ani diakritika nerozhodují: „cez“ zvýrazní „ČEZ“.
    // AttributedString je text, jehož části mohou mít vlastní vzhled.
    static func highlighted(_ name: String, matching text: String) -> AttributedString {
        var result = AttributedString(name)
        if let range = result.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) {
            result[range].foregroundColor = Color(.textBrand)
        }
        return result
    }
}

#Preview("Řádky") {
    Card(padding: 0, spacing: 0) {
        ForEach(SampleData.assets) { asset in
            AssetSearchRow(asset: asset, searchedText: "app")
        }
    }
    .padding()
    .background(Color(.bgCanvas))
}

#Preview("Nápověda · tmavý") {
    AssetSearchResultsView(query: "")
        .preferredColorScheme(.dark)
}
