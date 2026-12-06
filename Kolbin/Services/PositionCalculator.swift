import Foundation

// Pozice v jednom aktivu – vždy spočítaná z transakcí, nic z toho se neukládá.
// Všechny částky jsou v korunách.
struct Position: Identifiable {
    let asset: Asset
    let quantity: Decimal            // držené kusy
    let costBasis: Decimal           // pořizovací cena držených kusů (včetně poplatků za nákup)
    let price: PricePoint?           // poslední známá denní cena (v měně aktiva)
    let value: Decimal?              // hodnota v Kč, nil když chybí cena nebo kurz
    let hasOversell: Bool            // prodalo se víc kusů, než jich bylo

    var id: Int { asset.id }

    // Průměrná nákupní cena jednoho kusu v Kč.
    var averagePrice: Decimal {
        quantity > 0 ? costBasis / quantity : 0
    }

    // Nerealizovaný zisk: o kolik je pozice teď víc (nebo míň) než za kolik se koupila.
    var unrealizedProfit: Decimal? {
        value.map { $0 - costBasis }
    }

    // Zisk jako podíl z pořizovací ceny (0,15 = 15 %).
    var unrealizedPercent: Decimal? {
        guard let unrealizedProfit, costBasis > 0 else { return nil }
        return unrealizedProfit / costBasis
    }
}

// Souhrn účtu pro Detail účtu: pozice a čtyři částky z Figmy, všechno v korunách.
struct PortfolioSummary {
    var positions: [Position] = []        // jen aktiva, která se pořád drží
    var realizedProfit: Decimal = 0       // zisk z prodaných kusů (po poplatcích)
    var dividends: Decimal = 0            // připsané dividendy (hrubá částka − sražená daň)
    var fees: Decimal = 0                 // poplatky, které nepatří k obchodu
    var missingRates: [MissingRate] = []  // kurzy, které chyběly – čísla pak nejsou úplná
    // Realizovaný zisk a dividendy podle roku obchodu (Portfolia ukazují letošní rok).
    var realizedProfitByYear: [Int: Decimal] = [:]
    var dividendsByYear: [Int: Decimal] = [:]

    // Vloženo: kolik stojí držené pozice (pořizovací cena).
    var invested: Decimal {
        positions.reduce(0) { $0 + $1.costBasis }
    }

    // Hodnota účtu – součet pozic, u kterých známe cenu i kurz.
    var value: Decimal {
        positions.reduce(0) { $0 + ($1.value ?? 0) }
    }

    // Nerealizovaný zisk všech pozic, u kterých známe hodnotu.
    var unrealizedProfit: Decimal {
        positions.reduce(0) { $0 + ($1.unrealizedProfit ?? 0) }
    }

    // Nerealizovaný zisk jako podíl z pořizovací ceny oceněných pozic.
    var unrealizedPercent: Decimal? {
        let investedWithValue = positions.filter { $0.value != nil }.reduce(0) { $0 + $1.costBasis }
        guard investedWithValue > 0 else { return nil }
        return unrealizedProfit / investedWithValue
    }

    // Celkový zisk od začátku: nerealizovaný + realizovaný + dividendy − poplatky.
    // Z jeho změny se počítá zisk za období na Přehledu (PortfolioHistory).
    var totalProfit: Decimal {
        unrealizedProfit + realizedProfit + dividends - fees
    }

    // Pozice, u kterých chybí cena (nejsou v hodnotě účtu).
    var positionsWithoutPrice: [Position] {
        positions.filter { $0.price == nil }
    }

    // Počet pozic, které se pořád drží (bez úplně prodaných).
    var heldPositionCount: Int {
        positions.filter { $0.quantity > 0 }.count
    }
}

// Chybějící kurz ČNB – měna a den, pro který nebyl k dispozici žádný kurz.
struct MissingRate: Hashable {
    let currency: String
    let date: Date
}

// Výpočet pozic z transakcí.
//
// Transakce se procházejí od nejstarší:
//   nákup     kusy přibudou, pořizovací cena vzroste o kusy × cena + poplatek;
//             průměrná cena = pořizovací cena / kusy (vážený průměr)
//   prodej    kusy ubudou, pořizovací cena klesne o průměrnou cenu × prodané kusy,
//             takže průměrná cena zbytku se nezmění; realizovaný zisk = výnos − poplatek
//             − pořizovací cena prodaných kusů
//   dividenda připsaná částka (hrubá − sražená daň) do dividend
//   poplatek  do poplatků
// Ve stejném dni rozhoduje pořadí zapsání; prodej bez kusů počká na nákupy téhož dne.
// Každá částka se přepočítá na koruny kurzem ČNB ze dne obchodu. Hodnota pozice je
// kusy × poslední cena × kurz ze dne té ceny.
enum PositionCalculator {
    static func summary(transactions: [Transaction],
                        assets: [Int: Asset],
                        prices: [Int: PricePoint],
                        converter: CurrencyConverter) -> PortfolioSummary {
        var summary = PortfolioSummary()
        var missingRates = Set<MissingRate>()

        // Průběžný stav jednoho aktiva při procházení transakcí.
        struct Running {
            var quantity: Decimal = 0
            var costBasis: Decimal = 0
            var hasOversell = false
        }
        var running: [Int: Running] = [:]

        // Od nejstarší transakce; ve stejném dni podle toho, kdy byla zapsaná (id roste).
        let ordered = transactions.sorted { ($0.tradeDate, $0.id) < ($1.tradeDate, $1.id) }

        // Započítá jednu transakci do průběžného stavu aktiva a do souhrnu.
        func apply(_ transaction: Transaction) {
            let year = DateOnly.calendar.component(.year, from: transaction.tradeDate)
            // Přepočet částky transakce na koruny kurzem ze dne obchodu.
            func czk(_ amount: Decimal) -> Decimal? {
                let converted = converter.czk(amount, currency: transaction.currency, on: transaction.tradeDate)
                if converted == nil {
                    missingRates.insert(MissingRate(currency: transaction.currency, date: transaction.tradeDate))
                }
                return converted
            }

            switch transaction.type {
            case .buy:
                // Bez kurzu se transakce vynechá celá, aby průměrná cena nebyla špatně.
                guard let assetId = transaction.assetId,
                      let cost = czk(transaction.quantity * transaction.pricePerUnit + transaction.fee) else { return }
                var state = running[assetId] ?? Running()
                state.quantity += transaction.quantity
                state.costBasis += cost
                running[assetId] = state

            case .sell:
                guard let assetId = transaction.assetId,
                      let proceeds = czk(transaction.quantity * transaction.pricePerUnit - transaction.fee) else { return }
                var state = running[assetId] ?? Running()
                // Prodat jde nejvýš tolik kusů, kolik se drží. Prodej navíc se jen označí a do
                // zisku se nepočítá: neví se, za kolik se ty kusy koupily.
                let soldQuantity = min(transaction.quantity, state.quantity)
                var soldProceeds = proceeds
                if transaction.quantity > state.quantity {
                    state.hasOversell = true
                    soldProceeds = proceeds * soldQuantity / transaction.quantity
                }
                let averagePrice = state.quantity > 0 ? state.costBasis / state.quantity : 0
                let soldCost = averagePrice * soldQuantity
                summary.realizedProfit += soldProceeds - soldCost
                summary.realizedProfitByYear[year, default: 0] += soldProceeds - soldCost
                state.quantity -= soldQuantity
                state.costBasis -= soldCost
                running[assetId] = state

            case .dividend:
                if let received = czk(transaction.quantity * transaction.pricePerUnit - transaction.fee) {
                    summary.dividends += received
                    summary.dividendsByYear[year, default: 0] += received
                }

            case .fee:
                if let fee = czk(transaction.fee) {
                    summary.fees += fee
                }
            }
        }

        // Datum obchodu nemá čas, takže pořadí v rámci dne nemusí odpovídat skutečnosti:
        // ráno koupené a odpoledne prodané akcie mohl uživatel zapsat obráceně. Prodej,
        // na který v tu chvíli nejsou kusy, proto počká na konec dne, po nákupech téhož dne.
        var waitingSells: [Transaction] = []
        for (index, transaction) in ordered.enumerated() {
            let held = transaction.assetId.flatMap { running[$0]?.quantity } ?? 0
            if transaction.type == .sell && transaction.quantity > held {
                waitingSells.append(transaction)
            } else {
                apply(transaction)
            }
            // Poslední transakce dne: teď se započítají odložené prodeje.
            let isLastOfDay = index == ordered.count - 1 || ordered[index + 1].tradeDate != transaction.tradeDate
            if isLastOfDay {
                for sell in waitingSells {
                    apply(sell)
                }
                waitingSells = []
            }
        }

        // Pozice z aktiv, která se pořád drží (nebo u kterých se prodalo víc, než bylo).
        for (assetId, state) in running where state.quantity > 0 || state.hasOversell {
            guard let asset = assets[assetId] else { continue }
            let price = prices[assetId]
            var value: Decimal?
            if let price {
                // Hodnota = kusy × cena × kurz ČNB ze dne té ceny.
                value = converter.czk(state.quantity * price.closePrice, currency: asset.currency, on: price.priceDate)
                if value == nil {
                    missingRates.insert(MissingRate(currency: asset.currency, date: price.priceDate))
                }
            }
            summary.positions.append(Position(asset: asset, quantity: state.quantity, costBasis: state.costBasis,
                                              price: price, value: value, hasOversell: state.hasOversell))
        }

        // Nejcennější pozice nahoře; pozice bez hodnoty na konci.
        summary.positions.sort { ($0.value ?? -1) > ($1.value ?? -1) }
        summary.missingRates = missingRates.sorted { $0.date < $1.date }
        return summary
    }

    // Souhrn každého účtu zvlášť (klíč = id účtu). Průměrná cena i prodej platí vždy
    // jen v jednom účtu, proto se transakce všech účtů nepočítají dohromady jako jeden účet.
    static func summaries(transactions: [Transaction],
                          assets: [Int: Asset],
                          prices: [Int: PricePoint],
                          converter: CurrencyConverter) -> [Int: PortfolioSummary] {
        Dictionary(grouping: transactions, by: \.portfolioId).mapValues { portfolioTransactions in
            summary(transactions: portfolioTransactions, assets: assets, prices: prices, converter: converter)
        }
    }

    // Pozice jednoho aktiva ve více účtech sečtené do jedné (Detail aktiva, Moje pozice):
    // kusy, pořizovací cena a hodnota se sečtou, takže průměrná cena je vážený průměr
    // přes všechny účty. Hodnota je nil, když chybí u kterékoli pozice. nil = žádná pozice.
    static func total(of positions: [Position]) -> Position? {
        guard let first = positions.first else { return nil }
        let values = positions.compactMap(\.value)
        return Position(asset: first.asset,
                        quantity: positions.reduce(0) { $0 + $1.quantity },
                        costBasis: positions.reduce(0) { $0 + $1.costBasis },
                        price: first.price,
                        value: values.count == positions.count ? values.reduce(0, +) : nil,
                        hasOversell: positions.contains { $0.hasOversell })
    }

    // Pozice všech účtů, stejné aktivum ve více účtech sečtené do jedné (Všechny pozice
    // na Portfoliích). Dictionary(grouping:) roztřídí pozice podle aktiva.
    static func mergedByAsset(_ positions: [Position]) -> [Position] {
        Dictionary(grouping: positions, by: \.asset.id).values.compactMap { total(of: $0) }
    }

    // Souhrn více účtů dohromady (záložka Portfolia): pozice se dají za sebe (stejné
    // aktivum ve dvou účtech je tu dvakrát) a částky se sečtou.
    static func combined(_ summaries: [PortfolioSummary]) -> PortfolioSummary {
        var total = PortfolioSummary()
        var missingRates = Set<MissingRate>()
        for summary in summaries {
            total.positions += summary.positions
            total.realizedProfit += summary.realizedProfit
            total.dividends += summary.dividends
            total.fees += summary.fees
            // merge sečte částky stejného roku z obou slovníků.
            total.realizedProfitByYear.merge(summary.realizedProfitByYear, uniquingKeysWith: +)
            total.dividendsByYear.merge(summary.dividendsByYear, uniquingKeysWith: +)
            missingRates.formUnion(summary.missingRates)
        }
        total.missingRates = missingRates.sorted { $0.date < $1.date }
        return total
    }
}
