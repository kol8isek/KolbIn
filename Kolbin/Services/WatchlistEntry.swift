import Foundation

// Řádek seznamu sledovaných podle Figmy: aktivum s cenou v korunách, změnou za poslední
// obchodní den a cenami za poslední měsíc pro malý graf.
struct WatchlistEntry: Identifiable {
    let asset: Asset
    let addedAt: Date                 // kdy uživatel aktivum do seznamu přidal
    let czkPrice: Decimal?            // poslední cena v Kč; nil = cena nebo kurz zatím chybí
    let dailyChange: Decimal?         // změna za poslední obchodní den (0,032 = 3,2 %)
    let monthPoints: [ValuePoint]     // denní ceny za poslední měsíc v měně aktiva, od nejstarší

    var id: Int { asset.id }

    // Řádky jednoho seznamu z jeho položek, aktiv a cen. Položka, jejíž aktivum aplikace
    // nezná, se vynechá.
    //   cena v Kč:     poslední cena × kurz ČNB ze dne té ceny,
    //   změna za den:  proti předchozí ceně v měně aktiva, stejně jako Dnešní pohyby
    //                  na Přehledu (pohyb kurzu koruny se do ní nepočítá),
    //   malý graf:     ceny v měně aktiva ze stejného důvodu.
    static func entries(items: [WatchlistItem], assets: [Int: Asset], prices: WatchlistPrices) -> [WatchlistEntry] {
        items.compactMap { item in
            guard let asset = assets[item.assetId] else { return nil }
            let latest = prices.latest[asset.id]
            let history = prices.history[asset.id] ?? []
            // flatMap: s cenou se počítá, jen když nějaká je (jinak zůstane nil).
            let czkPrice = latest.flatMap { price in
                prices.converter.czk(price.closePrice, currency: asset.currency, on: price.priceDate)
            }
            let change = latest.flatMap { price in
                PortfolioHistory.dailyChange(latest: price, history: history)
            }
            return WatchlistEntry(asset: asset, addedAt: item.addedAt, czkPrice: czkPrice, dailyChange: change,
                                  monthPoints: history.map { ValuePoint(date: $0.priceDate, value: $0.closePrice) })
        }
    }
}

// Řazení řádků v seznamu sledovaných (nabídka „Denní změna ⌄“ ve Figmě).
enum WatchlistSort: CaseIterable {
    case dailyChange, name, recentlyAdded

    var title: String {
        switch self {
        case .dailyChange: return "Denní změna"
        case .name: return "Název"
        case .recentlyAdded: return "Naposledy přidané"
        }
    }

    // Seřadí řádky. Při shodě (stejná změna) rozhoduje název, aby pořadí bylo vždy stejné.
    func sorted(_ entries: [WatchlistEntry]) -> [WatchlistEntry] {
        switch self {
        case .dailyChange:
            // Největší růst nahoře, největší pokles dole. Řádek bez změny (chybí cena) je
            // na konci: dostane −10 000 %, méně, než může skutečná změna být (nejvýš −100 %).
            return entries.sorted { first, second in
                let firstChange = first.dailyChange ?? -100
                let secondChange = second.dailyChange ?? -100
                if firstChange != secondChange {
                    return firstChange > secondChange
                }
                return Self.isBeforeByName(first, second)
            }
        case .name:
            return entries.sorted(by: Self.isBeforeByName)
        case .recentlyAdded:
            return entries.sorted { $0.addedAt > $1.addedAt }
        }
    }

    // Abecední pořadí podle názvu, jak ho řadí systém („Alphabet“ před „AMD“, čísla podle
    // hodnoty).
    private static func isBeforeByName(_ first: WatchlistEntry, _ second: WatchlistEntry) -> Bool {
        first.asset.name.localizedStandardCompare(second.asset.name) == .orderedAscending
    }
}
