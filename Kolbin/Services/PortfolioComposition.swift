import Foundation

// Složení portfolia: z čeho se skládá hodnota všech účtů – podle typu aktiva, po aktivech,
// podle měny a podle účtů. Počítá se z pozic (PositionCalculator), všechno v korunách.
// Pozice bez ceny nebo kurzu (hodnota nil) a prodané pozice (hodnota 0) se nezapočítají.

// Jeden díl složení, např. „Akcie · 724 147 Kč · 58 %“.
struct CompositionSlice: Identifiable, Equatable {
    let id: String          // klíč skupiny: typ aktiva, id aktiva, měna, id účtu, nebo „ostatni“
    let title: String       // název pro zobrazení: „Akcie“, „Apple Inc.“, „USD“, „XTB“, „Ostatní“
    let value: Decimal      // hodnota v Kč
    let share: Decimal      // podíl z celkové hodnoty (0,58 = 58 %)
}

// Podle čeho se složení dělí – čipy nahoře na obrazovce Složení portfolia.
enum CompositionGrouping: CaseIterable {
    case type, asset, currency, account

    var title: String {
        switch self {
        case .type: return "Podle typu"
        case .asset: return "Aktiva"
        case .currency: return "Měny"
        case .account: return "Účty"
        }
    }
}

enum PortfolioComposition {
    // Kolik dílů nejvýš: graf má v design systému čtyři barvy (chart/1 až chart/4).
    static let maxSlices = 4

    // Všechny skupiny seřazené od největší, každá s podílem z celkové hodnoty.
    //   summaries:  souhrn každého účtu (klíč = id účtu)
    //   portfolios: účty uživatele – kvůli názvům při dělení podle účtů
    static func groups(by grouping: CompositionGrouping,
                       summaries: [Int: PortfolioSummary],
                       portfolios: [Portfolio]) -> [CompositionSlice] {
        var titles: [String: String] = [:]     // název každé skupiny (klíč = id skupiny)
        var values: [String: Decimal] = [:]    // součet hodnot každé skupiny v Kč

        for portfolio in portfolios {
            for position in summaries[portfolio.id]?.positions ?? [] {
                guard let value = position.value, value > 0 else { continue }
                let asset = position.asset
                let group: (id: String, title: String)
                switch grouping {
                case .type:
                    group = (asset.assetType.rawValue, asset.assetType.groupTitle)
                case .asset:
                    // Stejné aktivum ve více účtech se sečte do jedné skupiny.
                    group = ("\(asset.id)", asset.name)
                case .currency:
                    // Pence (GBX) patří k librám (GBP), stejně jako při přepočtu kurzem ČNB.
                    let currency = CurrencyConverter.cnbCurrency(for: asset.currency)
                    group = (currency, currency)
                case .account:
                    group = ("\(portfolio.id)", portfolio.name)
                }
                titles[group.id] = group.title
                values[group.id, default: 0] += value
            }
        }

        let total = values.values.reduce(0, +)
        guard total > 0 else { return [] }
        return values
            .map { id, value in
                CompositionSlice(id: id, title: titles[id] ?? id, value: value, share: value / total)
            }
            .sorted { first, second in
                // Od největší; stejně velké podle názvu, aby se pořadí při překreslení neměnilo.
                first.value != second.value ? first.value > second.value : first.title < second.title
            }
    }

    // Díly grafu: nejvýš čtyři. Když je skupin víc, zůstanou tři největší a zbytek
    // se sečte do dílu „Ostatní“, který je vždy poslední.
    static func slices(by grouping: CompositionGrouping,
                       summaries: [Int: PortfolioSummary],
                       portfolios: [Portfolio]) -> [CompositionSlice] {
        let all = groups(by: grouping, summaries: summaries, portfolios: portfolios)
        guard all.count > maxSlices else { return all }
        let largest = all.prefix(maxSlices - 1)
        let rest = all.dropFirst(maxSlices - 1)
        let others = CompositionSlice(id: "ostatni", title: "Ostatní",
                                      value: rest.reduce(0) { $0 + $1.value },
                                      share: rest.reduce(0) { $0 + $1.share })
        return Array(largest) + [others]
    }

    // Karta Největší pozice: aktiva od nejcennějšího, stejné aktivum ve více účtech
    // sečtené. Podíl je z hodnoty všech účtů.
    static func largestPositions(summaries: [Int: PortfolioSummary],
                                 portfolios: [Portfolio],
                                 count: Int = 5) -> [CompositionSlice] {
        Array(groups(by: .asset, summaries: summaries, portfolios: portfolios).prefix(count))
    }

    // Den kurzu ČNB, kterým se přepočítaly hodnoty v cizích měnách (patička obrazovky).
    // Hodnota pozice se přepočítává kurzem ze dne její poslední ceny; když se ceny liší
    // dnem, vrátí se nejnovější kurz. nil = vše je v korunách a nic se nepřepočítávalo.
    static func rateDate(summaries: [Int: PortfolioSummary], converter: CurrencyConverter) -> Date? {
        var newest: Date?
        for summary in summaries.values {
            for position in summary.positions {
                guard let value = position.value, value > 0,
                      position.asset.currency != "CZK",
                      let price = position.price,
                      let rate = converter.rate(for: CurrencyConverter.cnbCurrency(for: position.asset.currency),
                                                on: price.priceDate) else { continue }
                newest = max(newest ?? rate.rateDate, rate.rateDate)
            }
        }
        return newest
    }
}
