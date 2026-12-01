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

    // Hledání na burzách (serverová funkce asset-search) – jen na klepnutí, protože
    // se počítá do denního limitu. nil = zatím se nehledalo.
    @State private var exchangeResults: [ExchangeSearchResult]?
    @State private var isSearchingExchanges = false
    @State private var exchangeError: String?
    // Výsledek z burzy, který se právě přidává (u něj se točí kolečko).
    @State private var addingResult: ExchangeSearchResult?
    // Přidané aktivum, jehož detail se má otevřít (Přehled).
    @State private var addedAsset: Asset?

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.bgCanvas))
            // .task(id:) se spustí znovu po každé změně textu a předchozí hledání zruší.
            .task(id: query) {
                await search(after: .milliseconds(300))
            }
            // Po přidání aktiva z burzy se otevře jeho detail.
            .navigationDestination(item: $addedAsset) { asset in
                AssetDetailView(asset: asset)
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
            if results.isEmpty && exchangeResults == nil && !isSearchingExchanges && exchangeError == nil {
                // „Žádné výsledky“ s nabídkou hledat dál na burzách.
                ContentUnavailableView {
                    Label("Mezi aktivy nic není", systemImage: "magnifyingglass")
                } description: {
                    Text("„\(searchedText)“ zatím v aplikaci nikdo nemá. Zkuste ho najít na burzách.")
                } actions: {
                    exchangeSearchButton(searchedText)
                        .frame(maxWidth: 340)
                }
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
                if !results.isEmpty {
                    sectionTitle("Aktiva")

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
                    .padding(.bottom, 16)
                }

                exchangeSection(searchedText)
            }
            // Obsah zarovnaný doleva přes celou šířku (i když je v seznamu jen krátký text).
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.vertical, 16)
        }
        // Posunutím seznamu se schová klávesnice, aby byly vidět další výsledky.
        .scrollDismissesKeyboard(.immediately)
    }

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .textStyle(.smallBold)
            .textCase(.uppercase)
            .foregroundStyle(Color(.textSecondary))
            .padding(.leading, 4)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Na burzách

    // Část „Na burzách“: tlačítko pro hledání, kolečko, chyba, nebo výsledky.
    @ViewBuilder private func exchangeSection(_ searchedText: String) -> some View {
        if isSearchingExchanges {
            HStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .padding(.vertical, 16)
        } else if let exchangeResults {
            sectionTitle("Na burzách")
            // Chyba přidání nad seznamem, aby byla vidět hned (seznam bývá dlouhý).
            if let exchangeError {
                FormErrorText(exchangeError)
                    .padding(.bottom, 4)
            }
            if exchangeResults.isEmpty {
                Text("Na burzách se nic nenašlo.")
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .padding(.leading, 4)
            } else {
                Card(padding: 0, spacing: 0) {
                    ForEach(exchangeResults) { result in
                        Button {
                            Task { await add(result) }
                        } label: {
                            ExchangeSearchRow(result: result, isAdding: addingResult == result)
                        }
                        .buttonStyle(PressableButtonStyle())
                        .disabled(addingResult != nil)

                        if result.id != exchangeResults.last?.id {
                            RowDivider(leading: 72)
                        }
                    }
                }
            }
        } else {
            exchangeSearchButton(searchedText)
            if let exchangeError {
                FormErrorText(exchangeError)
                    .padding(.top, 8)
            }
        }
    }

    // „Hledat „nvidia“ na burzách“ – teprve po klepnutí se ptá serverová funkce.
    private func exchangeSearchButton(_ searchedText: String) -> some View {
        Button {
            Task { await searchExchanges(searchedText) }
        } label: {
            DashedButtonLabel(title: "Hledat „\(searchedText)“ na burzách", systemImage: "globe")
        }
        .buttonStyle(PressableButtonStyle())
    }

    private func searchExchanges(_ text: String) async {
        isSearchingExchanges = true
        exchangeError = nil
        // defer: kolečko zmizí vždy, i když se výsledky pro starý text zahodí.
        defer { isSearchingExchanges = false }
        do {
            let found = try await AssetService.searchExchanges(text)
            // Uživatel mezitím mohl text v poli změnit – výsledky pro starý text se zahodí.
            guard AssetService.searchText(from: query) == text else { return }
            exchangeResults = found
        } catch {
            guard AssetService.searchText(from: query) == text else { return }
            exchangeError = error.localizedDescription
        }
    }

    // Přidá vybrané aktivum z burzy do aplikace. Pak ho buď vrátí výběru (Nová
    // transakce), nebo otevře jeho detail (Přehled).
    private func add(_ result: ExchangeSearchResult) async {
        addingResult = result
        exchangeError = nil
        do {
            let asset = try await AssetService.add(result)
            if let onSelect {
                onSelect(asset)
            } else {
                addedAsset = asset
            }
        } catch {
            exchangeError = error.localizedDescription
        }
        addingResult = nil
    }

    // Počká delay a pak hledá. Když uživatel mezitím napíše další znak, .task(id:)
    // tuhle úlohu zruší a začne novou – dotaz tak odejde až po dopsání.
    private func search(after delay: Duration) async {
        // Nový text = staré výsledky z burz už neplatí.
        exchangeResults = nil
        exchangeError = nil
        isSearchingExchanges = false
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

// Řádek s aktivem nalezeným na burze: logo, název a „NVDA · US · Akcie · USD“.
// Vpravo ikona přidání, během přidávání kolečko.
struct ExchangeSearchRow: View {
    let result: ExchangeSearchResult
    let isAdding: Bool

    var body: some View {
        HStack(spacing: 12) {
            AssetLogo(ticker: result.assetType == .crypto
                      ? String(result.code.prefix { $0 != "-" })
                      : result.code)

            VStack(alignment: .leading, spacing: 2) {
                Text(result.name)
                    .textStyle(.textBold)
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(2)
                Text([result.code, result.exchange, result.assetType.title, result.currency].joined(separator: " · "))
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            if isAdding {
                ProgressView()
            } else {
                Image(systemName: "plus.circle")
                    .iconFont(size: 20, weight: .regular)
                    .foregroundStyle(Color(.textBrand))
                    .accessibilityLabel("Přidat")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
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
