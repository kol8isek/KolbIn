import Foundation
import SwiftData

// Sklad tržních dat v telefonu (SwiftData): denní ceny aktiv (poslední i historie
// pro grafy), ceny během dne (graf 1D) a kurzy ČNB. MarketDataService z něj čte nejdřív a na server se ptá, jen když tu data chybí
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
        // Nový model (CachedIntradayPrice z kroku 4.3) SwiftData do existujícího souboru
        // přidá sama. Kdyby to nešlo, soubor se smaže a založí znovu (viz init).
        guard let container = try? ModelContainer(for: CachedPrice.self, CachedRate.self, CachedHistoryRange.self,
                                                  CachedIntradayPrice.self,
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
    // Pro každé aktivum se načte jen jeden řádek: v telefonu je i dlouhá historie cen
    // a číst ji celou kvůli poslední ceně by bylo pomalé.
    func latestPrices(for assetIds: [Int]) -> [Int: (price: PricePoint, checkedAt: Date)] {
        var latest: [Int: (price: PricePoint, checkedAt: Date)] = [:]
        for assetId in assetIds {
            var descriptor = FetchDescriptor<CachedPrice>(
                predicate: #Predicate { $0.assetId == assetId },
                sortBy: [SortDescriptor(\.priceDate, order: .reverse)]
            )
            descriptor.fetchLimit = 1
            if let row = fetch(descriptor).first {
                latest[assetId] = (row.pricePoint, row.checkedAt)
            }
        }
        return latest
    }

    // Uloží poslední ceny ze serveru. Cena aktiva ve stejném dni se přepíše (během
    // obchodního dne se mění), jinak přibude nový řádek.
    func savePrices(_ prices: [PricePoint], checkedAt: Date) {
        upsert(prices, checkedAt: checkedAt)
    }

    // Uloží historii cen pro grafy. Na rozdíl od savePrices nemění, kdy se telefon
    // naposledy ptal na poslední cenu – historie se čte jen z tabulky a ceny neobnovuje.
    func saveHistory(_ prices: [PricePoint]) {
        upsert(prices, checkedAt: nil)
    }

    // Denní ceny aktiv od daného dne, u každého aktiva od nejstaršího (pro grafy).
    func history(for assetIds: [Int], from: Date) -> [Int: [PricePoint]] {
        let descriptor = FetchDescriptor<CachedPrice>(
            predicate: #Predicate { assetIds.contains($0.assetId) && $0.priceDate >= from },
            sortBy: [SortDescriptor(\.priceDate)]
        )
        var history: [Int: [PricePoint]] = [:]
        for row in fetch(descriptor) {
            history[row.assetId, default: []].append(row.pricePoint)
        }
        return history
    }

    // Smaže ceny aktiv, která uživatel už nemá (telefon drží jen data jeho aktiv),
    // i s jejich záznamem o historii a cenami během dne.
    func deletePrices(exceptFor assetIds: Set<Int>) {
        let keep = Array(assetIds)
        try? context?.delete(model: CachedPrice.self, where: #Predicate { !keep.contains($0.assetId) })
        try? context?.delete(model: CachedHistoryRange.self, where: #Predicate { !keep.contains($0.assetId) })
        try? context?.delete(model: CachedIntradayPrice.self, where: #Predicate { !keep.contains($0.assetId) })
        save()
    }

    // Zapíše ceny: existující řádek (stejné aktivum a den) přepíše, chybějící přidá.
    // checkedAt nil = u existujících řádků nechat původní čas, nové dostanou „nikdy“.
    private func upsert(_ prices: [PricePoint], checkedAt: Date?) {
        guard let context, let from = prices.map(\.priceDate).min() else { return }
        let assetIds = Array(Set(prices.map(\.assetId)))
        let existing = fetch(FetchDescriptor<CachedPrice>(
            predicate: #Predicate { assetIds.contains($0.assetId) && $0.priceDate >= from }))
        // Řádky podle klíče „aktivum|den“, aby se i v dlouhé historii daly rychle najít.
        // Do slovníku se přidávají i nově vložené řádky – kdyby stejný den přišel
        // dvakrát (z tabulky i od serverové funkce), platí ten pozdější.
        var rows: [String: CachedPrice] = [:]
        for row in existing {
            rows[Self.key(row.assetId, row.priceDate)] = row
        }
        for price in prices {
            let key = Self.key(price.assetId, price.priceDate)
            if let row = rows[key] {
                row.closePriceText = price.closePrice.description
                if let checkedAt {
                    row.checkedAt = checkedAt
                }
            } else {
                let row = CachedPrice(assetId: price.assetId, priceDate: price.priceDate,
                                      closePrice: price.closePrice, checkedAt: checkedAt ?? .distantPast)
                context.insert(row)
                rows[key] = row
            }
        }
        save()
    }

    private static func key(_ assetId: Int, _ date: Date) -> String {
        "\(assetId)|\(date.timeIntervalSince1970)"
    }

    // MARK: - Rozsah historie

    // Od kdy do kdy má telefon historii cen jednotlivých aktiv bez mezer.
    func historyRanges(for assetIds: [Int]) -> [Int: HistoryRange] {
        let rows = fetch(FetchDescriptor<CachedHistoryRange>(predicate: #Predicate { assetIds.contains($0.assetId) }))
        var ranges: [Int: HistoryRange] = [:]
        for row in rows {
            ranges[row.assetId] = row.range
        }
        return ranges
    }

    // Uloží nové rozsahy historie (přepíše dosavadní záznam aktiva).
    func saveHistoryRanges(_ ranges: [Int: HistoryRange]) {
        guard let context, !ranges.isEmpty else { return }
        let assetIds = Array(ranges.keys)
        let existing = fetch(FetchDescriptor<CachedHistoryRange>(predicate: #Predicate { assetIds.contains($0.assetId) }))
        for (assetId, range) in ranges {
            if let row = existing.first(where: { $0.assetId == assetId }) {
                row.fromDate = range.from
                row.untilDate = range.until
            } else {
                context.insert(CachedHistoryRange(assetId: assetId, range: range))
            }
        }
        save()
    }

    // MARK: - Ceny během dne (graf 1D)

    // Ceny aktiv během posledního obchodního dne, u každého aktiva od nejstarší.
    func intradayPrices(for assetIds: [Int]) -> [Int: [IntradayPoint]] {
        let descriptor = FetchDescriptor<CachedIntradayPrice>(
            predicate: #Predicate { assetIds.contains($0.assetId) },
            sortBy: [SortDescriptor(\.priceTime)]
        )
        var prices: [Int: [IntradayPoint]] = [:]
        for row in fetch(descriptor) {
            prices[row.assetId, default: []].append(row.point)
        }
        return prices
    }

    // Nahradí ceny během dne zadaných aktiv cenami ze serveru. Server drží jen poslední
    // obchodní den, proto se starší ceny smažou celé (aktivum, které na serveru ceny
    // nemá, je nemá ani v telefonu).
    func replaceIntradayPrices(_ prices: [IntradayPoint], for assetIds: [Int]) {
        guard let context, !assetIds.isEmpty else { return }
        try? context.delete(model: CachedIntradayPrice.self, where: #Predicate { assetIds.contains($0.assetId) })
        for price in prices where assetIds.contains(price.assetId) {
            context.insert(CachedIntradayPrice(point: price))
        }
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
        try? context?.delete(model: CachedHistoryRange.self)
        try? context?.delete(model: CachedIntradayPrice.self)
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
