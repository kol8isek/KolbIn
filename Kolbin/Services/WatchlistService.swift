import Foundation
import Observation
import Supabase

// Služba pro seznamy sledovaných aktiv (tabulky watchlist a watchlist_item).
//
// Načte seznamy, jejich položky a aktiva, na která položky odkazují. Aktiva přijdou
// jedním dotazem přes .in("id_asset", ...), ne po jednom. Kdo vidí který řádek, hlídají
// pravidla RLS v databázi (položky přes svůj seznam), proto se tu nefiltruje podle
// uživatele. Po každé změně se upraví i data v paměti, takže se obrazovky hned
// překreslí bez nového načítání. Službu vytváří MainTabView, po odhlášení zanikne i s daty.
@MainActor
@Observable
final class WatchlistService {
    // Seznamy seřazené podle sort_order, stejné pořadí podle data založení.
    private(set) var watchlists: [Watchlist] = []
    // Položky všech seznamů.
    private(set) var items: [WatchlistItem] = []
    // Aktiva, na která položky odkazují, podle id.
    private(set) var assets: [Int: Asset] = [:]
    // Už se data aspoň jednou načetla?
    private(set) var hasLoaded = false
    // Chyba posledního načtení (česká hláška). Obrazovka ji po zobrazení vynuluje.
    var loadError: String?

    init() {}

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    init(watchlists: [Watchlist], items: [WatchlistItem], assets: [Asset]) {
        self.watchlists = watchlists
        self.items = items
        self.assets = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0) })
        self.hasLoaded = true
    }

    // MARK: - Načtení

    // Načte seznamy, položky a jejich aktiva. Seznamy a položky se načítají souběžně
    // (async let), aktiva až potom – teprve z položek je jasné, která to jsou.
    // Položek je málo (desítky), proto stačí jeden dotaz bez stránkování.
    func load() async {
        loadError = nil
        do {
            async let listRows: [Watchlist] = supabase.from("watchlist")
                .select()
                .order("sort_order")
                .order("created_at")
                .execute()
                .value
            async let itemRows: [WatchlistItem] = supabase.from("watchlist_item")
                .select()
                .execute()
                .value
            let loadedLists = try await listRows
            let loadedItems = try await itemRows

            // Aktiva všech položek jedním dotazem. Set odstraní aktiva, která jsou ve více seznamech.
            let assetIds = Array(Set(loadedItems.map(\.assetId)))
            var loadedAssets: [Asset] = []
            if !assetIds.isEmpty {
                loadedAssets = try await supabase.from("asset")
                    .select()
                    .in("id_asset", values: assetIds)
                    .execute()
                    .value
            }
            watchlists = loadedLists
            items = loadedItems
            assets = Dictionary(uniqueKeysWithValues: loadedAssets.map { ($0.id, $0) })
            hasLoaded = true
        } catch where error.isCancellation {
            // Zrušené načítání není chyba – zůstanou dříve načtené seznamy.
        } catch {
            loadError = WatchlistError(error).localizedDescription
        }
    }

    // MARK: - Dotazy pro obrazovky

    // Položky jednoho seznamu.
    func items(in watchlist: Watchlist) -> [WatchlistItem] {
        items.filter { $0.watchlistId == watchlist.id }
    }

    // Je aktivum v daném seznamu?
    func contains(_ assetId: Int, in watchlist: Watchlist) -> Bool {
        items.contains { $0.watchlistId == watchlist.id && $0.assetId == assetId }
    }

    // Sleduje uživatel aktivum aspoň v jednom seznamu?
    func isWatched(_ assetId: Int) -> Bool {
        items.contains { $0.assetId == assetId }
    }

    // Všechna sledovaná aktiva, každé jednou (i když je ve více seznamech).
    // nil, dokud se seznamy nenačetly – pak ještě není jasné, co uživatel sleduje.
    var watchedAssetIds: Set<Int>? {
        hasLoaded ? Set(items.map(\.assetId)) : nil
    }

    // MARK: - Změny seznamů

    // Založí seznam. Databáze vrátí celý nový řádek (s id a datem založení), ten se
    // přidá na konec. Vrátí ho, aby do něj Detail aktiva mohl rovnou přidat aktivum.
    @discardableResult
    func create(_ input: WatchlistInput) async throws -> Watchlist {
        do {
            let created: Watchlist = try await supabase.from("watchlist")
                .insert(input)
                .select()
                .single()
                .execute()
                .value
            watchlists.append(created)
            return created
        } catch {
            throw WatchlistError(error)
        }
    }

    // Přejmenuje seznam a v paměti nahradí starou verzi novou.
    func rename(_ watchlist: Watchlist, with input: WatchlistInput) async throws {
        do {
            let updated: Watchlist = try await supabase.from("watchlist")
                .update(input)
                .eq("id_watchlist", value: watchlist.id)
                .select()
                .single()
                .execute()
                .value
            if let index = watchlists.firstIndex(where: { $0.id == watchlist.id }) {
                watchlists[index] = updated
            }
        } catch {
            throw WatchlistError(error)
        }
    }

    // Smaže seznam. Jeho položky smaže databáze sama (ON DELETE CASCADE), aktiva zůstanou.
    func delete(_ watchlist: Watchlist) async throws {
        do {
            try await supabase.from("watchlist")
                .delete()
                .eq("id_watchlist", value: watchlist.id)
                .execute()
            watchlists.removeAll { $0.id == watchlist.id }
            items.removeAll { $0.watchlistId == watchlist.id }
        } catch {
            throw WatchlistError(error)
        }
    }

    // MARK: - Aktiva v seznamech

    // Přidá aktivum do seznamu: vloží jen řádek do watchlist_item, který na aktivum
    // odkazuje. Do tabulky asset se nic nezapisuje, takže ani ve druhém seznamu se
    // aktivum nezdvojí. Aktivum, které už v seznamu je, se znovu nepřidá.
    func add(_ asset: Asset, to watchlist: Watchlist) async throws {
        guard !contains(asset.id, in: watchlist) else { return }
        do {
            let created: WatchlistItem = try await supabase.from("watchlist_item")
                .insert(WatchlistItemInput(watchlistId: watchlist.id, assetId: asset.id))
                .select()
                .single()
                .execute()
                .value
            items.append(created)
            assets[asset.id] = asset
        } catch let error as PostgrestError where error.code == "23505" {
            // Primární klíč (seznam + aktivum) už existuje – aktivum mezitím přidal
            // jiný telefon. 23505 je kód PostgreSQL pro porušení jedinečnosti.
            throw WatchlistError.alreadyInList
        } catch {
            throw WatchlistError(error)
        }
    }

    // Odebere aktivum ze seznamu. Aktivum samo (tabulka asset) zůstane.
    func remove(_ assetId: Int, from watchlist: Watchlist) async throws {
        do {
            try await supabase.from("watchlist_item")
                .delete()
                .eq("id_watchlist", value: watchlist.id)
                .eq("id_asset", value: assetId)
                .execute()
            items.removeAll { $0.watchlistId == watchlist.id && $0.assetId == assetId }
        } catch {
            throw WatchlistError(error)
        }
    }

    // MARK: - Kontrola formuláře

    // Zkontroluje název před uložením. Vrátí českou hlášku, nebo nil, když je vše v pořádku.
    // editingId: id přejmenovávaného seznamu (jeho vlastní název se za shodu nepočítá).
    static func validationError(for input: WatchlistInput, existing: [Watchlist], editingId: Int?) -> String? {
        if input.name.isEmpty {
            return "Zadejte název seznamu."
        }
        // Limit odpovídá sloupci name varchar(80). Znaky se počítají jako v databázi
        // (unicodeScalars), stejně jako u názvu účtu.
        if input.name.unicodeScalars.count > 80 {
            return "Název může mít nejvýš 80 znaků."
        }
        // Stejný název hlídá i databáze. Tady se kontroluje dřív a bez ohledu
        // na velká a malá písmena, aby vedle sebe nebyly seznamy „Evropa“ a „evropa“.
        let isDuplicate = existing.contains { other in
            other.id != editingId && other.name.caseInsensitiveCompare(input.name) == .orderedSame
        }
        if isDuplicate {
            return WatchlistError.duplicateName.localizedDescription
        }
        return nil
    }
}

// Chyby při práci se seznamy, každá se srozumitelnou českou hláškou.
enum WatchlistError: LocalizedError {
    case duplicateName   // seznam s tímto názvem už existuje
    case alreadyInList   // aktivum už v seznamu je
    case offline         // chyba sítě
    case unknown         // cokoli jiného

    init(_ error: Error) {
        if let error = error as? WatchlistError {
            self = error
        } else if error is URLError {
            self = .offline
        } else if let error = error as? PostgrestError, error.code == "23505" {
            // 23505 je kód PostgreSQL pro porušení jedinečnosti (unique) – tady název seznamu.
            self = .duplicateName
        } else {
            self = .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .duplicateName: return "Seznam s tímto názvem už máte. Zvolte jiný název."
        case .alreadyInList: return "Tahle firma už v seznamu je."
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .unknown: return "Něco se nepovedlo. Zkuste to prosím znovu."
        }
    }
}
