import SwiftUI

// Detail aktiva podle Figmy: cena v korunách se změnou za poslední obchodní den, graf
// ceny za zvolené období, pozice uživatele ve všech účtech, tlačítka Transakce,
// Upozornění a Sledovat, místo pro novinky a karta Informace.
//
// Cena i graf jsou v korunách: cena každého dne × kurz ČNB z toho dne. Data se berou
// nejdřív z telefonu a co chybí, doplní server (MarketDataService.loadAssetPrices).
// Graf 1D ukazuje ceny během posledního obchodního dne po 15 minutách (loadIntraday).
// Hvězdička nahoře i tlačítko Sledovat otevřou nabídku seznamů sledovaných: klepnutím
// na seznam se aktivum do něj přidá, nebo z něj odebere. Tlačítko Upozornění otevře okno
// Nové upozornění (plný zvonek = aktivum už má zapnuté upozornění). Novinky přibudou
// v kroku 6.1.
struct AssetDetailView: View {
    let asset: Asset

    @Environment(PortfolioService.self) private var portfolioService
    @Environment(TransactionService.self) private var transactionService
    @Environment(MarketDataService.self) private var marketData
    @Environment(WatchlistService.self) private var watchlistService
    @Environment(PriceAlertService.self) private var alertService
    @Environment(\.locale) private var locale
    // Velikost textu nastavená v telefonu (Dynamic Type).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    // Období grafu; výchozí měsíc jako ve Figmě.
    @State private var period: ChartPeriod = .month
    @State private var prices = AssetPrices()
    // Ceny během posledního obchodního dne pro graf 1D (v měně aktiva).
    @State private var intraday: [IntradayPoint] = []
    // Den pod prstem v grafu (nil = nic není vybrané).
    @State private var selectedDate: Date?
    // Kolik načítání právě běží – při rychlém přepínání období se mohou překrývat.
    @State private var runningLoads = 0
    @State private var loadError: String?
    @State private var isAddingTransaction = false
    // Je otevřený formulář nového seznamu sledovaných (položka Nový seznam… v nabídce)?
    @State private var isCreatingWatchlist = false
    @State private var isCreatingAlert = false
    // Chyba při přidání do seznamu nebo odebrání ze seznamu (česká hláška).
    @State private var watchlistError: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    priceSection
                }

                VStack(spacing: 16) {
                    chartArea
                        .frame(height: 240)
                        // Graf vede přes celou šířku obrazovky, jako ve Figmě.
                        .padding(.horizontal, -Spacing.screenPadding)
                    PeriodPicker(selection: $period)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let loadError {
                    FormErrorText(loadError)
                }

                positionsCard

                actionButtons

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Novinky")
                    newsPlaceholder
                }

                VStack(alignment: .leading, spacing: 12) {
                    SectionHeader(title: "Informace")
                    informationCard
                }

                Text("Ceny mohou být zpožděné. \(AppInfo.name) zobrazuje čísla, ale neposkytuje investiční doporučení.")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            .padding(.horizontal, Spacing.screenPadding)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
        .background(Color(.bgCanvas))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Hvězdička vpravo nahoře jako ve Figmě. Vyplněná, když je aktivum aspoň
            // v jednom seznamu.
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    watchlistMenuItems
                } label: {
                    Label(isWatched ? "Sledováno" : "Sledovat", systemImage: isWatched ? "star.fill" : "star")
                }
            }
        }
        // Stažením dolů se zeptá serveru znovu, i když jsou data čerstvá.
        .refreshable {
            await load(force: true)
        }
        // Načte se při otevření, při změně období, po změně transakcí (nová transakce
        // změní pozice a aktivum se může stát drženým) a po přidání do seznamu
        // sledovaných nebo odebrání z posledního seznamu (stejně tak u upozornění).
        .task(id: LoadKey(period: period, transactions: transactionService.transactions, isWatched: isWatched,
                          hasAlert: hasAlert)) {
            await load(force: false)
        }
        // Seznamy se načítají po přihlášení. Když se to tehdy nepovedlo (bez internetu),
        // zkusí se to znovu – nabídka hvězdičky je potřebuje.
        .task {
            if !watchlistService.hasLoaded {
                await watchlistService.load()
            }
        }
        .onChange(of: period) {
            selectedDate = nil
        }
        .sheet(isPresented: $isAddingTransaction) {
            TransactionFormView(transaction: nil, asset: asset, portfolioId: preselectedPortfolioId)
        }
        .sheet(isPresented: $isCreatingAlert) {
            PriceAlertFormView(asset: asset)
        }
        // Nový seznam z nabídky: aktivum se do něj po založení rovnou přidá.
        .sheet(isPresented: $isCreatingWatchlist) {
            WatchlistFormView(watchlist: nil) { created in
                addToWatchlist(created)
            }
        }
        .alert("Seznam se nepodařilo změnit", isPresented: isShowingWatchlistError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(watchlistError ?? "")
        }
    }

    // MARK: - Načítání

    private struct LoadKey: Equatable {
        let period: ChartPeriod
        let transactions: [Transaction]
        let isWatched: Bool
        let hasAlert: Bool
    }

    private var isLoading: Bool {
        runningLoads > 0
    }

    // Drží uživatel aktivum (má s ním transakce)?
    private var isHeld: Bool {
        transactionService.transactions.contains { $0.assetId == asset.id }
    }

    // Je aktivum aspoň v jednom seznamu sledovaných?
    private var isWatched: Bool {
        watchlistService.isWatched(asset.id)
    }

    // Má aktivum nesplněné cenové upozornění (zapnuté nebo vypnuté)?
    private var hasAlert: Bool {
        alertService.trackedAssetIds?.contains(asset.id) == true
    }

    private func load(force: Bool) async {
        let from = AssetChart.startDate(for: period, today: DateOnly.today)
        let isHeld = isHeld
        // Data aktiv, která uživatel drží, sleduje nebo má s upozorněním, se ukládají
        // do telefonu, ostatních jen do paměti.
        let isTracked = isHeld || isWatched || hasAlert
        // Nejdřív to, co má telefon – obrazovka se ukáže hned, bez čekání na síť.
        // Výjimka: aktivum, které uživatel právě přidal do seznamu, telefon ještě nemá
        // (bylo jen v paměti). Pak zůstanou dosavadní ceny, dokud je server nedoplní,
        // aby cena a graf na chvíli nezmizely. Totéž po odebrání z posledního seznamu.
        let cachedPrices = marketData.cachedAssetPrices(for: asset, from: from, isTracked: isTracked)
        if cachedPrices.latest != nil || prices.latest == nil {
            prices = cachedPrices
        }
        if period == .day {
            let cachedDay = marketData.cachedIntraday(for: [asset.id], isTracked: isTracked)[asset.id] ?? []
            if !cachedDay.isEmpty || intraday.isEmpty {
                intraday = cachedDay
            }
        }
        runningLoads += 1
        defer { runningLoads -= 1 }

        // Moje pozice potřebují ceny a kurzy všech transakcí, stejně jako Detail účtu.
        // Bez změn a do 15 minut od poslední kontroly to na server nic nepošle.
        if isHeld {
            await marketData.load(for: transactionService.transactions, assets: transactionService.assets,
                                  force: force)
        }
        do {
            // U drženého aktiva cenu při obnovení už stáhl load výše, proto force jen u ostatních.
            prices = try await marketData.loadAssetPrices(for: asset, from: from, isTracked: isTracked,
                                                          force: force && !isHeld)
            // Graf 1D: ceny během dne. Do 15 minut od poslední kontroly se server neptá.
            if period == .day {
                intraday = try await marketData.loadIntraday(for: [asset.id], isTracked: isTracked,
                                                             force: force)[asset.id] ?? []
            }
            loadError = nil
        } catch where error.isCancellation || Task.isCancelled {
            // Zrušené načítání (jiné období, odchod z obrazovky) není chyba.
        } catch {
            loadError = error is URLError
                ? "Nejste připojeni k internetu. Ukazujeme naposledy uložené ceny."
                : "Ceny se nepodařilo načíst. Zkuste to prosím znovu."
        }
    }

    // MARK: - Hlavička a cena

    private var header: some View {
        HStack(spacing: 12) {
            AssetLogo(ticker: asset.displaySymbol, size: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.name)
                    .textStyle(.heading2)
                    .foregroundStyle(Color(.textPrimary))
                Text(headerDetails)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
        }
        .accessibilityElement(children: .combine)
    }

    // „AAPL · US · Akcie“. U kryptoměny se burza vynechá – kód „CC“ by nic neřekl.
    private var headerDetails: String {
        var parts = [asset.displaySymbol]
        if let exchange = asset.exchange, asset.assetType != .crypto {
            parts.append(exchange)
        }
        parts.append(asset.assetType.title)
        return parts.joined(separator: " · ")
    }

    // Cena v korunách, změna za den a řádek s cenou v měně aktiva a kurzem.
    @ViewBuilder private var priceSection: some View {
        if let latest = prices.latest {
            // Bez kurzu (výjimečně) se cena ukáže aspoň v měně aktiva.
            let czk = prices.converter.czk(latest.closePrice, currency: asset.currency, on: latest.priceDate)
            VStack(alignment: .leading, spacing: 8) {
                Text(czk ?? latest.closePrice,
                     format: .currency(code: czk == nil ? asset.currency : "CZK").precision(.fractionLength(2)))
                    .textStyle(.numberHero)
                    .monospacedDigit()
                    .foregroundStyle(Color(.textPrimary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .numberTransition(value: czk ?? latest.closePrice)
                changeRow(latest)
                sourceRow(latest)
            }
        } else if isLoading {
            ProgressView()
                .frame(height: 48)
        } else {
            Text("Cenu tohoto aktiva zatím nemáme.")
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
        }
    }

    // „↗ +128,40 Kč · 2,4 % dnes“ – změna proti předchozímu obchodnímu dni.
    @ViewBuilder private func changeRow(_ latest: PricePoint) -> some View {
        if let change = AssetChart.dailyChange(latest: latest, history: prices.history,
                                               currency: asset.currency, converter: prices.converter) {
            let amount = change.amount.formatted(.currency(code: "CZK").precision(.fractionLength(2))
                .sign(strategy: .always(showZero: false)).locale(locale))
            let percent = abs(change.percent).formatted(.percent.precision(.fractionLength(1)).locale(locale))
            HStack(spacing: 6) {
                HStack(spacing: 4) {
                    if change.amount != 0 {
                        Image(systemName: change.amount > 0 ? "arrow.up.right" : "arrow.down.right")
                            .iconFont(size: 13, weight: .bold)
                    }
                    Text("\(amount) · \(percent)")
                        .textStyle(.textBold)
                        .monospacedDigit()
                }
                .foregroundStyle(ChangeLabel.color(for: change.amount))
                Text(dayText(latest.priceDate))
                    .textStyle(.textRegular)
                    .foregroundStyle(Color(.textSecondary))
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            // VoiceOver šipku nevidí, dostane procento se znaménkem.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Změna \(dayText(latest.priceDate)) \(amount), "
                                + change.percent.formatted(.percent.precision(.fractionLength(1))
                                    .sign(strategy: .always()).locale(locale)))
        }
    }

    // „232,15 USD · kurz ČNB 23,615“ a štítek, jak stará je cena. Když se vedle sebe
    // nevejdou (velké písmo), je štítek pod textem.
    private func sourceRow(_ latest: PricePoint) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                foreignPrice(latest)
                priceAgeBadge(latest)
            }
            VStack(alignment: .leading, spacing: 6) {
                foreignPrice(latest)
                priceAgeBadge(latest)
            }
        }
    }

    // Cena v měně aktiva a kurz ČNB, kterým se přepočítala. U aktiva v korunách nic.
    @ViewBuilder private func foreignPrice(_ latest: PricePoint) -> some View {
        if asset.currency != "CZK" {
            let cnbCurrency = CurrencyConverter.cnbCurrency(for: asset.currency)
            // Kód měny („232,15 USD“), ne symbol – „US$“ by se pletl s jinými dolary.
            let price = latest.closePrice.formatted(.currency(code: asset.currency).presentation(.isoCode)
                .locale(locale))
            if let rate = prices.converter.rate(for: cnbCurrency, on: latest.priceDate) {
                let rateText = rate.rate.formatted(.number.precision(.fractionLength(3)).locale(locale))
                // Některé měny mají kurz za 100 jednotek (100 JPY).
                let perAmount = rate.amount == 1 ? "" : " za \(rate.amount) \(cnbCurrency)"
                Text("\(price) · kurz ČNB \(rateText)\(perAmount)")
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
            } else {
                Text(price)
                    .textStyle(.descriptionRegular)
                    .foregroundStyle(Color(.textTertiary))
            }
        }
    }

    // Dnešní cena je zpožděná asi o 15 minut (EODHD); o víkendu a ve svátek je poslední
    // cenou zavírací cena posledního obchodního dne.
    private func priceAgeBadge(_ latest: PricePoint) -> some View {
        Badge(latest.priceDate == DateOnly.today
              ? "Zpožděno 15 min"
              : "Zavírací cena · \(DateOnly.dayAndMonth(latest.priceDate, locale: locale))")
    }

    // „dnes“, nebo „za 4. 12.“, když poslední cena není dnešní.
    private func dayText(_ date: Date) -> String {
        date == DateOnly.today ? "dnes" : "za \(DateOnly.dayAndMonth(date, locale: locale))"
    }

    // MARK: - Graf

    // 1D: ceny během posledního obchodního dne, ostatní období: ceny po dnech.
    @ViewBuilder private var chartArea: some View {
        let points = period == .day
            ? IntradayChart.points(prices: intraday, currency: asset.currency, converter: prices.converter)
            : AssetChart.points(prices: prices.history, currency: asset.currency, converter: prices.converter)
        if points.count >= 2 {
            AssetPriceChart(points: points, selectedDate: $selectedDate, showsTime: period == .day)
        } else if isLoading {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Text(period == .day ? "Průběh posledního obchodního dne zatím nemáme." : "Pro toto období zatím nemáme ceny.")
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    // MARK: - Moje pozice

    // Pozice aktiva v jednotlivých účtech, ve kterých se pořád drží.
    private var positionRows: [(portfolio: Portfolio, position: Position)] {
        let transactions = transactionService.transactions.filter { $0.assetId == asset.id }
        // Každý účet zvlášť, stejně jako v Detailu účtu (průměrná cena platí v jednom účtu).
        let summaries = PositionCalculator.summaries(transactions: transactions, assets: transactionService.assets,
                                                     prices: marketData.prices, converter: marketData.converter)
        return portfolioService.portfolios.compactMap { portfolio in
            guard let position = summaries[portfolio.id]?.positions.first(where: { $0.quantity > 0 }) else {
                return nil
            }
            return (portfolio, position)
        }
    }

    // Karta Moje pozice: součet přes všechny účty a pod ním řádek každého účtu.
    // Aktivum, které uživatel nedrží, kartu nemá.
    @ViewBuilder private var positionsCard: some View {
        let rows = positionRows
        if let total = PositionCalculator.total(of: rows.map(\.position)) {
            Card(spacing: 16) {
                HStack {
                    Text("Moje pozice")
                        .textStyle(.heading3)
                        .foregroundStyle(Color(.textPrimary))
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    if rows.count > 1 {
                        Badge(Self.accountsText(rows.count), kind: .brand)
                    }
                }

                let quantityTile = StatTile(title: asset.assetType == .crypto ? "Množství" : "Počet kusů",
                                            value: total.quantity, unit: asset.quantityUnit)
                let averageTile = StatTile(title: "Průměrná nákupní cena", value: total.averagePrice)
                let valueTile = StatTile(title: "Aktuální hodnota", value: total.value)
                let profitTile = StatTile(title: "Nerealizovaný zisk", value: total.unrealizedProfit, isProfit: true,
                                          percent: total.unrealizedPercent)
                if dynamicTypeSize.isAccessibilitySize {
                    // Při největším písmu (pro zrakově postižené) se dvě dlaždice vedle sebe
                    // nevejdou, proto jsou pod sebou.
                    VStack(spacing: 12) {
                        quantityTile
                        averageTile
                        valueTile
                        profitTile
                    }
                } else {
                    // Grid: mřížka 2 × 2, sloupce mají stejnou šířku.
                    Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                        GridRow {
                            quantityTile
                            averageTile
                        }
                        GridRow {
                            valueTile
                            profitTile
                        }
                    }
                }

                VStack(spacing: 0) {
                    ForEach(rows, id: \.portfolio.id) { row in
                        RowDivider(leading: 0)
                        // Klepnutí na účet otevře Detail účtu.
                        NavigationLink(value: row.portfolio) {
                            accountRow(row.portfolio, row.position)
                        }
                        .buttonStyle(PressableButtonStyle())
                    }
                }
            }
        }
    }

    // „XTB · 12 ks · průměr 4 050 Kč“ a vpravo nerealizovaný zisk v tom účtu.
    // Při největším písmu je zisk pod textem, vedle by se nevešel.
    private func accountRow(_ portfolio: Portfolio, _ position: Position) -> some View {
        // AnyLayout: stejný obsah jednou vedle sebe, jednou pod sebou.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
            : AnyLayout(HStackLayout(spacing: 12))
        return HStack(spacing: 12) {
            PortfolioLogo(portfolio: portfolio, broker: portfolioService.broker(for: portfolio), size: 40)
            layout {
                VStack(alignment: .leading, spacing: 2) {
                    Text(portfolio.name)
                        .textStyle(.textBold)
                        .foregroundStyle(Color(.textPrimary))
                        .lineLimit(1)
                    // Delší text (kryptoměna s mnoha číslicemi) se zalomí, neořízne.
                    Text(positionDetails(position))
                        .textStyle(.descriptionRegular)
                        .foregroundStyle(Color(.textSecondary))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let profit = position.unrealizedProfit {
                    Text(profit, format: .currency(code: "CZK").precision(.fractionLength(0))
                        .sign(strategy: .always(showZero: false)))
                        .textStyle(.textBold)
                        .monospacedDigit()
                        .foregroundStyle(ChangeLabel.color(for: profit))
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    // „12 ks · průměr 4 050 Kč“, u kryptoměny „0,004 BTC · průměr 2 210 000 Kč“.
    private func positionDetails(_ position: Position) -> String {
        let quantity = position.quantity.formatted(.number.precision(.fractionLength(0...8)).locale(locale))
        // Levná aktiva (pod 100 Kč) s haléři, jinak celé koruny.
        let decimals = position.averagePrice < 100 ? 2 : 0
        let average = position.averagePrice.formatted(.currency(code: "CZK").precision(.fractionLength(decimals))
            .locale(locale))
        return "\(quantity) \(asset.quantityUnit) · průměr \(average)"
    }

    // „Ve 2 účtech“, „V 5 účtech“. Před 2, 3 a 4 se píše „ve“ (vyslovuje se „ve dvou“).
    // Víc než 11 účtů s jedním aktivem se nečeká, proto stačí tohle jednoduché pravidlo.
    static func accountsText(_ count: Int) -> String {
        (2...4).contains(count) ? "Ve \(count) účtech" : "V \(count) účtech"
    }

    // Účet předvybraný ve formuláři transakce: ten, ve kterém se aktivum drží, nebo jediný účet.
    private var preselectedPortfolioId: Int? {
        let rows = positionRows
        if rows.count == 1 {
            return rows.first?.portfolio.id
        }
        let portfolios = portfolioService.portfolios
        return portfolios.count == 1 ? portfolios.first?.id : nil
    }

    // MARK: - Tlačítka

    // Tři menší tlačítka vedle sebe jako ve Figmě. Když se vedle sebe nevejdou (velké
    // písmo, úzký telefon), jsou pod sebou, aby se popisky nezkracovaly. ViewThatFits
    // vybere první z rozložení, které se vejde na šířku.
    private var actionButtons: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                actionButtonItems
            }
            VStack(spacing: 8) {
                actionButtonItems
            }
        }
        // Styl platí pro všechna tři tlačítka uvnitř.
        .buttonStyle(AppButtonStyle(.secondary, isCompact: true))
    }

    // Tlačítka Transakce, Upozornění a Sledovat (pro obě rozložení stejná).
    @ViewBuilder private var actionButtonItems: some View {
        Button {
            isAddingTransaction = true
        } label: {
            Label("Transakce", systemImage: "plus")
        }

        // Otevře Nové upozornění. Plný zvonek: aktivum už má zapnuté upozornění
        // (všechna upozornění jsou ve Sledovaných v části Upozornění).
        Button {
            isCreatingAlert = true
        } label: {
            Label("Upozornění", systemImage: alertService.hasWaitingAlert(for: asset.id) ? "bell.fill" : "bell")
        }

        // Stejná nabídka seznamů jako hvězdička nahoře. menuStyle(.button): nabídka
        // vypadá jako tlačítko a přebírá jeho styl (AppButtonStyle v actionButtons).
        Menu {
            watchlistMenuItems
        } label: {
            Label(isWatched ? "Sledováno" : "Sledovat", systemImage: isWatched ? "star.fill" : "star")
        }
        .menuStyle(.button)
    }

    // MARK: - Seznamy sledovaných

    // Položky nabídky hvězdičky a tlačítka Sledovat.
    private var watchlistMenuItems: some View {
        WatchlistMenuItems(asset: asset) {
            isCreatingWatchlist = true
        } showError: { message in
            watchlistError = message
        }
    }

    // Přidá aktivum do nově založeného seznamu. Když se to nepovede, seznam už existuje
    // a aktivum do něj jde přidat znovu z nabídky.
    private func addToWatchlist(_ watchlist: Watchlist) {
        Task {
            do {
                try await watchlistService.add(asset, to: watchlist)
            } catch {
                watchlistError = error.localizedDescription
            }
        }
    }

    private var isShowingWatchlistError: Binding<Bool> {
        Binding(
            get: { watchlistError != nil },
            set: { isShowing in
                if !isShowing {
                    watchlistError = nil
                }
            }
        )
    }

    // MARK: - Novinky a informace

    // Místo pro novinky k aktivu (krok 6.1).
    private var newsPlaceholder: some View {
        Card {
            Label("Připravujeme", systemImage: "newspaper")
                .textStyle(.textBold)
                .foregroundStyle(Color(.textPrimary))
            Text("Zprávy o tomto aktivu se shrnutím od AI se tu objeví v další verzi aplikace.")
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
        }
    }

    // Údaje o aktivu jako ve Figmě. Řádek bez hodnoty (kryptoměna nemá ISIN) se vynechá.
    private var informationCard: some View {
        Card(padding: 0, spacing: 0) {
            if let isin = asset.isin {
                InformationRow(label: "ISIN", value: isin)
                RowDivider(leading: 16)
            }
            if let exchange = asset.exchange, asset.assetType != .crypto {
                InformationRow(label: "Burza", value: exchange)
                RowDivider(leading: 16)
            }
            InformationRow(label: "Měna obchodování", value: asset.currency)
            RowDivider(leading: 16)
            InformationRow(label: "Typ", value: asset.assetType.title)
            if let latest = prices.latest {
                RowDivider(leading: 16)
                // Ceny stahuje serverová funkce prices z EODHD; den poslední ceny.
                InformationRow(label: "Zdroj ceny",
                               value: "EODHD · " + (latest.priceDate == DateOnly.today
                                                    ? "dnes" : DateOnly.formatted(latest.priceDate)))
            }
        }
    }
}

// Řádek karty Informace: popisek vlevo, hodnota vpravo.
private struct InformationRow: View {
    let label: String
    let value: String

    var body: some View {
        HStack {
            Text(label)
                .textStyle(.textRegular)
                .foregroundStyle(Color(.textSecondary))
            Spacer(minLength: 12)
            Text(value)
                .textStyle(.textBold)
                .foregroundStyle(Color(.textPrimary))
                // ISIN se kopíruje do jiných aplikací, proto jde text označit.
                .textSelection(.enabled)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .accessibilityElement(children: .combine)
    }
}

#Preview("Akcie ve dvou účtech") {
    // Druhý nákup Applu v Trading 212, aby karta Moje pozice měla dva účty.
    let secondBuy = Transaction(id: 7, portfolioId: 2, assetId: 1, type: .buy, quantity: 8, pricePerUnit: 190,
                                fee: 0, currency: "USD", tradeDate: DateOnly.date(from: "2026-10-01") ?? Date(),
                                externalId: nil, source: .manual, importedAt: nil, note: nil, createdAt: Date())
    return NavigationStack {
        AssetDetailView(asset: SampleData.assets[0])
    }
    .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
    .environment(TransactionService(transactions: SampleData.transactions + [secondBuy], assets: SampleData.assets))
    .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates,
                                   history: SampleData.priceHistory, intraday: SampleData.intraday))
    .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                  assets: SampleData.assets))
    .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
}

#Preview("Kryptoměna · tmavý") {
    NavigationStack {
        AssetDetailView(asset: SampleData.assets[3])
    }
    .environment(PortfolioService(portfolios: SampleData.portfolios, brokers: SampleData.brokers))
    .environment(TransactionService(transactions: SampleData.transactions, assets: SampleData.assets))
    .environment(MarketDataService(prices: SampleData.prices, rates: SampleData.rates,
                                   history: SampleData.priceHistory, intraday: SampleData.intraday))
    .environment(WatchlistService(watchlists: SampleData.watchlists, items: SampleData.watchlistItems,
                                  assets: SampleData.assets))
    .environment(PriceAlertService(alerts: SampleData.priceAlerts, assets: SampleData.assets))
    .environment(\.locale, Locale(identifier: "cs_CZ"))
    .preferredColorScheme(.dark)
}
