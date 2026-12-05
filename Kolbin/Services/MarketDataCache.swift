import Foundation
import SwiftData

// Sklad tržních dat v telefonu (SwiftData): poslední ceny aktiv a kurzy ČNB.
// MarketDataService z něj čte nejdřív a na server se ptá, jen když tu data chybí
// nebo jsou stará. Pro celou aplikaci je jeden (shared); testy a náhledy si vytvoří
// vlastní, jen v paměti.
@MainActor
final class MarketDataCache {
    static let shared = MarketDataCache()

    // nil = sklad v telefonu nejde otevřít ani po smazání a založení znovu. Aplikace pak
    // funguje dál, jen si nic nepamatuje a data bere pokaždé ze serveru.
    private let context: ModelContext?

    // Kdy se telefon naposledy ptal serveru na kurzy (UserDefaults, maže se s kopií).
    private let ratesCheckedKey = "marketCache.ratesCheckedAt"
    // Sklad jen v paměti (testy, náhledy) si čas nepamatuje v UserDefaults,
    // aby neměnil nastavení aplikace.
    private let isInMemory: Bool
    private var inMemoryRatesCheckedAt: Date?

    init(inMemory: Bool = false) {
        isInMemory = inMemory
        if inMemory {
            context = Self.openStore(ModelConfiguration(isStoredInMemoryOnly: true))
            return
        }
        // Soubor je ve složce Caches: iOS ho nezálohuje (data jdou kdykoli stáhnout znovu)
        // a při nedostatku místa ho smí smazat. cloudKitDatabase: .none – kopie se
        // nesynchronizuje přes iCloud.
        let configuration = ModelConfiguration(url: Self.storeURL, cloudKitDatabase: .none)
        if let context = Self.openStore(configuration) {
            self.context = context
        } else {
            // Soubor nejde otevřít (poškozený, nebo ze starší verze aplikace s jinou
            // strukturou). Je to jen kopie dat ze serveru, takže se smaže a založí znovu.
            Self.deleteStoreFiles()
            context = Self.openStore(configuration)
        }
    }

    // Kde je sklad v telefonu: Library/Caches/MarketData.store.
    private static let storeURL = URL.cachesDirectory.appending(path: "MarketData.store")

    private static func openStore(_ configuration: ModelConfiguration) -> ModelContext? {
        guard let container = try? ModelContainer(for: CachedPrice.self, CachedRate.self,
                                                  configurations: configuration) else { return nil }
        return ModelContext(container)
    }

    // SwiftData ukládá do databáze SQLite: vedle hlavního souboru jsou ještě dva pomocné.
    private static func deleteStoreFiles() {
        for suffix in ["", "-shm", "-wal"] {
            let url = URL(filePath: storeURL.path(percentEncoded: false) + suffix)
            try? FileManager.default.removeItem(at: url)
        }
    }

    // MARK: - Ceny

    // Poslední uložená cena každého z aktiv a kdy se na ni telefon naposledy ptal serveru.
    func latestPrices(for assetIds: [Int]) -> [Int: (price: PricePoint, checkedAt: Date)] {
        let descriptor = FetchDescriptor<CachedPrice>(
            predicate: #Predicate { assetIds.contains($0.assetId) },
            sortBy: [SortDescriptor(\.priceDate, order: .reverse)]
        )
        var latest: [Int: (price: PricePoint, checkedAt: Date)] = [:]
        // Řádky jsou od nejnovějšího dne, ke každému aktivu se vezme první.
        for row in fetch(descriptor) where latest[row.assetId] == nil {
            latest[row.assetId] = (row.pricePoint, row.checkedAt)
        }
        return latest
    }

    // Uloží ceny ze serveru. Cena aktiva ve stejném dni se přepíše (během obchodního
    // dne se mění), jinak přibude nový řádek.
    func savePrices(_ prices: [PricePoint], checkedAt: Date) {
        guard let context, !prices.isEmpty else { return }
        let assetIds = prices.map(\.assetId)
        let existing = fetch(FetchDescriptor<CachedPrice>(predicate: #Predicate { assetIds.contains($0.assetId) }))
        for price in prices {
            if let row = existing.first(where: { $0.assetId == price.assetId && $0.priceDate == price.priceDate }) {
                row.closePriceText = price.closePrice.description
                row.checkedAt = checkedAt
            } else {
                context.insert(CachedPrice(assetId: price.assetId, priceDate: price.priceDate,
                                           closePrice: price.closePrice, checkedAt: checkedAt))
            }
        }
        save()
    }

    // Smaže ceny aktiv, která uživatel už nemá (telefon drží jen data jeho aktiv).
    func deletePrices(exceptFor assetIds: Set<Int>) {
        let keep = Array(assetIds)
        try? context?.delete(model: CachedPrice.self, where: #Predicate { !keep.contains($0.assetId) })
        save()
    }

    // MARK: - Kurzy

    // Kurzy zadaných měn od daného dne, od nejstaršího.
    func rates(for currencies: [String], from: Date) -> [ExchangeRate] {
        let descriptor = FetchDescriptor<CachedRate>(
            predicate: #Predicate { currencies.contains($0.currency) && $0.rateDate >= from },
            sortBy: [SortDescriptor(\.rateDate)]
        )
        return fetch(descriptor).map(\.exchangeRate)
    }

    // Od kdy do kdy má telefon kurzy jedné měny, nebo nil, když žádné.
    func rateCoverage(for currency: String) -> (first: Date, last: Date)? {
        var oldest = FetchDescriptor<CachedRate>(predicate: #Predicate { $0.currency == currency },
                                                 sortBy: [SortDescriptor(\.rateDate)])
        oldest.fetchLimit = 1
        var newest = FetchDescriptor<CachedRate>(predicate: #Predicate { $0.currency == currency },
                                                 sortBy: [SortDescriptor(\.rateDate, order: .reverse)])
        newest.fetchLimit = 1
        guard let first = fetch(oldest).first, let last = fetch(newest).first else { return nil }
        return (first.rateDate, last.rateDate)
    }

    // Uloží kurzy ze serveru. Vyhlášený kurz se už nemění, proto se ukládají jen kurzy,
    // které v telefonu ještě nejsou.
    func saveRates(_ rates: [ExchangeRate]) {
        guard let context, let from = rates.map(\.rateDate).min() else { return }
        let currencies = Array(Set(rates.map(\.currency)))
        let existing = fetch(FetchDescriptor<CachedRate>(
            predicate: #Predicate { currencies.contains($0.currency) && $0.rateDate >= from }))
        // Set „měna|den“ pro rychlé zjištění, jestli kurz už v telefonu je.
        var known = Set(existing.map { "\($0.currency)|\($0.rateDate.timeIntervalSince1970)" })
        for rate in rates {
            let key = "\(rate.currency)|\(rate.rateDate.timeIntervalSince1970)"
            guard !known.contains(key) else { continue }
            known.insert(key)
            context.insert(CachedRate(currency: rate.currency, rateDate: rate.rateDate,
                                      rate: rate.rate, amount: rate.amount))
        }
        save()
    }

    var ratesCheckedAt: Date? {
        get {
            isInMemory ? inMemoryRatesCheckedAt : UserDefaults.standard.object(forKey: ratesCheckedKey) as? Date
        }
        set {
            if isInMemory {
                inMemoryRatesCheckedAt = newValue
            } else {
                UserDefaults.standard.set(newValue, forKey: ratesCheckedKey)
            }
        }
    }

    // MARK: - Odhlášení

    // Smaže celou kopii tržních dat (při odhlášení – další uživatel začíná načisto).
    func deleteAll() {
        try? context?.delete(model: CachedPrice.self)
        try? context?.delete(model: CachedRate.self)
        save()
        ratesCheckedAt = nil
    }

    // MARK: - Pomocné funkce

    private func fetch<Model: PersistentModel>(_ descriptor: FetchDescriptor<Model>) -> [Model] {
        (try? context?.fetch(descriptor)) ?? []
    }

    // Uložení změn. Když se nepovede, data se příště jen znovu stáhnou ze serveru.
    private func save() {
        try? context?.save()
    }
}
