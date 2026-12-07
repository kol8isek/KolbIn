import SwiftUI

// Záložka Sledované podle Figmy: seznamy firem, které uživatel sleduje, i když je
// nevlastní (funkce 9). Nahoře přepínač Seznamy | Upozornění, pod ním čipy seznamů
// a firmy vybraného seznamu s cenou v korunách, změnou za den a malým grafem ceny
// za poslední měsíc.
//
// Seznam jde založit (+ nahoře nebo čip Nový), podržením čipu přejmenovat nebo smazat.
// Firmu do seznamu přidá tlačítko Přidat firmu do seznamu (hledání aktiv) nebo
// hvězdička v Detailu aktiva, podržením řádku se ze seznamu odebere. Klepnutí na řádek
// otevře Detail aktiva. Zvonek u firmy znamená zapnuté cenové upozornění.
//
// Část Upozornění (PriceAlertsSection) ukazuje cenová upozornění (funkce 10). Tlačítko +
// v ní otevře hledání aktiv a potom okno Nové upozornění. Ceny firem ze seznamů
// i firem s upozorněním se načítají najednou a po načtení se upozornění zkontrolují.
struct WatchlistView: View {
    @Environment(WatchlistService.self) private var service
    @Environment(PriceAlertService.self) private var alertService
    @Environment(MarketDataService.self) private var marketData

    // Část obrazovky pod přepínačem.
    @State private var section: WatchlistSection = .lists
    // Vybraný seznam (id); nil nebo smazaný seznam = první seznam.
    @State private var selectedId: Int?
    @State private var sort: WatchlistSort = .dailyChange
    // Ceny a kurzy všech sledovaných aktiv najednou – přepnutí seznamu pak nic nenačítá.
    @State private var prices = WatchlistPrices()
    // Kolik načítání cen právě běží (mohou se překrývat, viz Detail aktiva).
    @State private var runningLoads = 0
    @State private var pricesError: String?

    @State private var isCreating = false
    // Seznam otevřený ve formuláři pro přejmenování (nil = formulář není otevřený).
    @State private var renamedWatchlist: Watchlist?
    // Seznam, u kterého se čeká na potvrzení smazání.
    @State private var watchlistToDelete: Watchlist?
    @State private var isAddingAsset = false
    // Hledání aktiva pro nové upozornění a aktivum, pro které se otevře Nové upozornění.
    @State private var isPickingAlertAsset = false
    @State private var pickedAlertAsset: Asset?
    @State private var alertAsset: Asset?
    // Chyba při změně seznamu (smazání, přidání nebo odebrání firmy).
    @State private var actionError: String?

    var body: some View {
        NavigationStack {
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.bgCanvas))
                .navigationTitle("Sledované")
                .toolbar {
                    if service.hasLoaded {
                        // V části Seznamy přidá + nový seznam, v části Upozornění nové upozornění.
                        ToolbarItem(placement: .topBarTrailing) {
                            Button {
                                if section == .lists {
                                    isCreating = true
                                } else {
                                    isPickingAlertAsset = true
                                }
                            } label: {
                                Image(systemName: "plus")
                            }
                            .accessibilityLabel(section == .lists ? "Nový seznam" : "Nové upozornění")
                        }
                    }
                }
                // Klepnutí na řádek (NavigationLink(value:)) otevře Detail aktiva.
                .navigationDestination(for: Asset.self) { asset in
                    AssetDetailView(asset: asset)
                }
                // Klepnutí na účet v kartě Moje pozice v Detailu aktiva otevře Detail účtu.
                .navigationDestination(for: Portfolio.self) { portfolio in
                    PortfolioDetailView(portfolioId: portfolio.id)
                }
                .sheet(isPresented: $isCreating) {
                    // Nový seznam se rovnou vybere.
                    WatchlistFormView(watchlist: nil) { created in
                        selectedId = created.id
                    }
                }
                // sheet(item:) se otevře, jakmile renamedWatchlist není nil, a dostane ho.
                .sheet(item: $renamedWatchlist) { watchlist in
                    WatchlistFormView(watchlist: watchlist)
                }
                .sheet(isPresented: $isAddingAsset) {
                    AssetPickerView { asset in
                        if let watchlist = selectedWatchlist {
                            add(asset, to: watchlist)
                        }
                    }
                }
                // Nové upozornění: nejdřív hledání aktiva. Okno Nové upozornění se otevře až
                // po zavření hledání (onDismiss) – dvě okna přes sebe naráz otevřít nejde.
                .sheet(isPresented: $isPickingAlertAsset, onDismiss: {
                    alertAsset = pickedAlertAsset
                    pickedAlertAsset = nil
                }) {
                    AssetPickerView { asset in
                        pickedAlertAsset = asset
                    }
                }
                .sheet(item: $alertAsset) { asset in
                    PriceAlertFormView(asset: asset)
                }
                // presenting: okno dostane vybraný seznam a pracuje s ním, i když se výběr
                // při zavírání okna vynuluje.
                .alert("Smazat seznam?", isPresented: isConfirmingDelete, presenting: watchlistToDelete) { watchlist in
                    Button("Smazat", role: .destructive) {
                        Task { await delete(watchlist) }
                    }
                    Button("Zrušit", role: .cancel) {}
                } message: { watchlist in
                    Text("Seznam „\(watchlist.name)“ se smaže. Firmy v ostatních seznamech zůstanou.")
                }
                .alert("Seznam se nepodařilo změnit", isPresented: isShowingActionError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(actionError ?? "")
                }
                .alert("Seznamy se nepodařilo obnovit", isPresented: isShowingRefreshError) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(service.loadError ?? "")
                }
                // Seznamy načítá už MainTabView po přihlášení. Když se to nepovedlo,
                // zkusí se to znovu při otevření záložky.
                .task {
                    if !service.hasLoaded {
                        await service.load()
                    }
                }
                // Ceny při otevření a po každé změně sledovaných aktiv (přidání, odebrání,
                // nové upozornění).
                .task(id: priceAssetIds) {
                    await loadPrices(force: false)
                }
        }
    }

    // Načítání, chyba, nebo obsah záložky.
    @ViewBuilder private var content: some View {
        if service.hasLoaded {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text(countText)
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))

                    // „Upozornění (4)“ – počet nesplněných upozornění.
                    SegmentedPicker(selection: $section,
                                    counts: [.alerts: alertService.pendingAlerts.count])

                    switch section {
                    case .lists:
                        lists
                    case .alerts:
                        PriceAlertsSection(prices: prices)
                    }
                }
                .padding(.horizontal, Spacing.screenPadding)
                .padding(.bottom, 24)
            }
            .refreshable {
                // Vlastní úloha (Task): SwiftUI obnovení stažením někdy přeruší a s ním by se
                // zrušily i rozběhnuté dotazy na server. force: zeptat se serveru i na ceny
                // a kurzy, které má telefon čerstvé.
                await Task {
                    await service.load()
                    await alertService.load()
                    await loadPrices(force: true)
                }.value
            }
        } else if let loadError = service.loadError {
            ContentUnavailableView {
                Label("Seznamy se nepodařilo načíst", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loadError)
            } actions: {
                Button("Zkusit znovu") {
                    Task { await service.load() }
                }
                .buttonStyle(AppButtonStyle(.secondary))
                .frame(maxWidth: 240)
            }
        } else {
            ProgressView()
        }
    }

    // „3 seznamy · 18 firem“. Firma ve více seznamech se počítá jednou. Číslo se formátuje
    // podle nastavení telefonu.
    private var countText: String {
        let listCount = service.watchlists.count
        var text = "\(listCount.formatted()) \(czechPlural(listCount, one: "seznam", few: "seznamy", many: "seznamů"))"
        let assetCount = service.watchedAssetIds?.count ?? 0
        if assetCount > 0 {
            text += " · \(assetCount.formatted()) \(czechPlural(assetCount, one: "firma", few: "firmy", many: "firem"))"
        }
        return text
    }

    // MARK: - Seznamy

    // Vybraný seznam: ten, na který uživatel klepl, jinak první.
    private var selectedWatchlist: Watchlist? {
        service.watchlists.first { $0.id == selectedId } ?? service.watchlists.first
    }

    // Čipy seznamů, tlačítko pro přidání firmy a firmy vybraného seznamu.
    @ViewBuilder private var lists: some View {
        if let watchlist = selectedWatchlist {
            chips(selected: watchlist)
            addAssetButton
            entries(of: watchlist)
        } else {
            ContentUnavailableView {
                Label("Zatím žádné seznamy", systemImage: "star")
            } description: {
                Text("Vytvořte seznam firem, které chcete sledovat, i když je nevlastníte. Jedna firma může být ve více seznamech.")
            } actions: {
                Button("Vytvořit seznam") {
                    isCreating = true
                }
                .buttonStyle(AppButtonStyle(.primary))
                .frame(maxWidth: 240)
            }
            .padding(.top, 24)
        }
    }

    // Čipy „Technologie (12)“ a na konci čip „Nový“. Podržením čipu se seznam
    // přejmenuje nebo smaže. Čipy se dají posunout do strany.
    private func chips(selected: Watchlist) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(service.watchlists) { watchlist in
                    Chip(title: "\(watchlist.name) (\(service.items(in: watchlist).count))",
                         isSelected: watchlist.id == selected.id) {
                        selectedId = watchlist.id
                    }
                    // Menu po podržení prstu na čipu.
                    .contextMenu {
                        Button("Přejmenovat", systemImage: "pencil") {
                            renamedWatchlist = watchlist
                        }
                        Button("Smazat", systemImage: "trash", role: .destructive) {
                            watchlistToDelete = watchlist
                        }
                    }
                }
                newListChip
            }
            // Stín a okraje čipů se u kraje posuvné plochy neořízne.
            .padding(.vertical, 2)
        }
        .padding(.top, 2)
    }

    // Čip „+ Nový“ s čárkovaným okrajem, jako ve Figmě.
    private var newListChip: some View {
        Button {
            isCreating = true
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "plus")
                    .iconFont(size: 14, weight: .semibold)
                Text("Nový")
                    .textStyle(.descriptionBold)
            }
            .foregroundStyle(Color(.textBrand))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(minHeight: 36)
            .overlay {
                Capsule()
                    .strokeBorder(Color(.borderStrong), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
            }
            .contentShape(Capsule())
        }
        .buttonStyle(PressableButtonStyle())
        .accessibilityLabel("Nový seznam")
    }

    // Tlačítko ve tvaru hledacího pole jako ve Figmě. Otevře hledání aktiv a vybrané
    // aktivum přidá do vybraného seznamu.
    private var addAssetButton: some View {
        Button {
            isAddingAsset = true
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "plus")
                    .iconFont(size: 18)
                Text("Přidat firmu do seznamu")
                    .textStyle(.textRegular)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color(.textTertiary))
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 46)
            // Stín jen pod bílou plochou, ne pod textem (stejně jako u karty).
            .background {
                RoundedRectangle(cornerRadius: 14)
                    .fill(Color(.bgSurface))
                    .cardShadow()
            }
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(PressableButtonStyle())
    }

    // Řazení a karta s firmami seznamu, nebo text, že je seznam prázdný.
    @ViewBuilder private func entries(of watchlist: Watchlist) -> some View {
        let entries = sort.sorted(WatchlistEntry.entries(items: service.items(in: watchlist),
                                                         assets: service.assets, prices: prices))
        if entries.isEmpty {
            Card {
                Text("V seznamu zatím nejsou žádné firmy. Přidáte je tlačítkem výše nebo hvězdičkou v detailu aktiva.")
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
        } else {
            sortRow(count: entries.count)

            if let pricesError {
                FormErrorText(pricesError)
            }

            // Při prvním načtení ještě nejsou žádné ceny – místo řádků „Bez ceny“ kolečko.
            if runningLoads > 0 && prices.latest.isEmpty {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Card(padding: 0, spacing: 0) {
                    ForEach(entries) { entry in
                        NavigationLink(value: entry.asset) {
                            AssetRow(ticker: entry.asset.displaySymbol,
                                     name: entry.asset.name,
                                     detail: details(of: entry.asset),
                                     value: entry.czkPrice,
                                     currencyCode: "CZK",
                                     change: entry.dailyChange,
                                     // Levná aktiva (pod 100 Kč) s haléři, jinak celé koruny.
                                     valueDecimals: (entry.czkPrice ?? 0) < 100 ? 2 : 0,
                                     chartPoints: entry.monthPoints,
                                     hasAlert: alertService.hasWaitingAlert(for: entry.asset.id))
                        }
                        .buttonStyle(PressableButtonStyle())
                        // Menu po podržení prstu na řádku.
                        .contextMenu {
                            Button("Odebrat ze seznamu", systemImage: "star.slash", role: .destructive) {
                                remove(entry.asset, from: watchlist)
                            }
                        }

                        if entry.id != entries.last?.id {
                            RowDivider(leading: 72)
                        }
                    }
                }

                // Vysvětlení zvonku, jen když ho některá firma v seznamu má.
                if entries.contains(where: { alertService.hasWaitingAlert(for: $0.asset.id) }) {
                    Label("Zvonek u firmy znamená nastavené cenové upozornění.", systemImage: "bell")
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textTertiary))
                        .padding(.horizontal, 4)
                }
            }
        }
    }

    // „12 firem“ a vpravo nabídka řazení („Denní změna“), stejně jako u pozic účtu.
    private func sortRow(count: Int) -> some View {
        HStack {
            Text("\(count.formatted()) \(czechPlural(count, one: "firma", few: "firmy", many: "firem"))")
                .textStyle(.descriptionBold)
                .foregroundStyle(Color(.textSecondary))
            Spacer(minLength: 8)
            Menu {
                Picker("Řazení", selection: $sort) {
                    ForEach(WatchlistSort.allCases, id: \.self) { sort in
                        Text(sort.title).tag(sort)
                    }
                }
            } label: {
                HStack(spacing: 2) {
                    Text(sort.title)
                    Image(systemName: "chevron.down")
                        .iconFont(size: 12, weight: .semibold)
                }
                .textStyle(.descriptionBold)
                .foregroundStyle(Color(.textBrand))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Řazení: \(sort.title)")
        }
        .padding(.horizontal, 4)
    }

    // „NVDA · NASDAQ“. U kryptoměny „BTC · Krypto“ – kód burzy „CC“ by nic neřekl a kratší
    // název skupiny se vejde vedle malého grafu. Bez burzy (fond) typ aktiva.
    private func details(of asset: Asset) -> String {
        if asset.assetType == .crypto {
            return "\(asset.displaySymbol) · \(asset.assetType.groupTitle)"
        }
        if let exchange = asset.exchange {
            return "\(asset.displaySymbol) · \(exchange)"
        }
        return "\(asset.displaySymbol) · \(asset.assetType.title)"
    }

    // MARK: - Načítání a změny

    // Aktiva, jejichž ceny záložka potřebuje: firmy ze seznamů a firmy s nesplněným
    // upozorněním (karty upozornění ukazují aktuální cenu).
    private var priceAssetIds: Set<Int> {
        (service.watchedAssetIds ?? []).union(alertService.trackedAssetIds ?? [])
    }

    // Ceny a kurzy všech těchto aktiv: nejdřív z telefonu, co chybí, doplní server.
    // Potom se zkontrolují upozornění – i když server neodpověděl, podle uložených cen.
    private func loadPrices(force: Bool) async {
        let assets = priceAssetIds.sorted().compactMap { service.assets[$0] ?? alertService.assets[$0] }
        guard !assets.isEmpty else { return }
        prices = marketData.cachedWatchlistPrices(for: assets)
        runningLoads += 1
        defer { runningLoads -= 1 }
        do {
            prices = try await marketData.loadWatchlistPrices(for: assets, force: force)
            pricesError = nil
        } catch where error.isCancellation || Task.isCancelled {
            // Zrušené načítání (změna seznamu, odchod ze záložky) není chyba.
            return
        } catch {
            pricesError = error is URLError
                ? "Nejste připojeni k internetu. Ukazujeme naposledy uložené ceny."
                : "Ceny se nepodařilo načíst. Zkuste to prosím znovu."
        }
        await alertService.check(prices: prices)
    }

    private func add(_ asset: Asset, to watchlist: Watchlist) {
        Task {
            do {
                try await service.add(asset, to: watchlist)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func remove(_ asset: Asset, from watchlist: Watchlist) {
        Task {
            do {
                try await service.remove(asset.id, from: watchlist)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func delete(_ watchlist: Watchlist) async {
        do {
            try await service.delete(watchlist)
        } catch {
            actionError = error.localizedDescription
        }
    }

    // MARK: - Okna s chybou a potvrzením

    // Okno je vidět, dokud je vybraný seznam ke smazání. Zavřením okna se výběr zruší.
    private var isConfirmingDelete: Binding<Bool> {
        Binding(
            get: { watchlistToDelete != nil },
            set: { isShowing in
                if !isShowing {
                    watchlistToDelete = nil
                }
            }
        )
    }

    private var isShowingActionError: Binding<Bool> {
        Binding(
            get: { actionError != nil },
            set: { isShowing in
                if !isShowing {
                    actionError = nil
                }
            }
        )
    }

    // Chyba při obnovení stažením dolů. Při prvním načtení se chyba ukáže místo obsahu.
    private var isShowingRefreshError: Binding<Bool> {
        Binding(
            get: { service.hasLoaded && service.loadError != nil },
            set: { isShowing in
                if !isShowing {
                    service.loadError = nil
                }
            }
        )
    }
}

// Části záložky Sledované (přepínač nahoře).
enum WatchlistSection: SegmentOption {
    case lists, alerts

    var title: String {
        switch self {
        case .lists: return "Seznamy"
        case .alerts: return "Upozornění"
        }
    }
}

#Preview("Seznamy") {
    WatchlistView()
        .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                      assets: SampleData.assets))
        .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates,
                                       history: SampleData.priceHistory))
        .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
        .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
        .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
        .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Bez seznamů · tmavý") {
    WatchlistView()
        .environment(WatchlistService(watchlists: [], items: [], assets: []))
        .environment(MarketDataService(prices: [], rates: []))
        .environment(PortfolioService(portfolios: [], brokers: []))
        .environment(TransactionService(transactions: [], assets: []))
        .environment(PriceAlertService(alerts: [], assets: []))
        .preferredColorScheme(.dark)
}
