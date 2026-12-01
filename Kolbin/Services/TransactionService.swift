import Foundation
import Observation
import Supabase

// Služba pro transakce přihlášeného uživatele (tabulka transaction).
//
// Načte všechny transakce najednou – kdo vidí které, hlídá RLS přes portfolio – a k nim
// aktiva, kterých se týkají. Jsou to dva dotazy: transakce a pak aktiva najednou
// přes .in("id_asset", ...), ne po jednom. Obrazovky si transakce vyfiltrují podle
// účtu. Po každé změně se upraví i seznam v paměti, takže se všechno hned přepočítá.
// Službu vytváří MainTabView, po odhlášení zanikne i s daty.
@MainActor
@Observable
final class TransactionService {
    // Všechny transakce uživatele, nejnovější nahoře.
    private(set) var transactions: [Transaction] = []
    // Aktiva, kterých se transakce týkají, podle id.
    private(set) var assets: [Int: Asset] = [:]
    private(set) var hasLoaded = false
    // Chyba posledního načtení (česká hláška). Obrazovka ji po zobrazení vynuluje.
    var loadError: String?

    init() {}

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    init(transactions: [Transaction], assets: [Asset]) {
        self.transactions = Self.sorted(transactions)
        self.assets = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0) })
        self.hasLoaded = true
    }

    // MARK: - Načtení

    func load() async {
        loadError = nil
        do {
            let rows: [Transaction] = try await supabase.from("transaction")
                .select()
                .execute()
                .value
            // Aktiva všech transakcí jedním dotazem. Set odstraní opakující se id.
            let assetIds = Array(Set(rows.compactMap(\.assetId)))
            var loadedAssets: [Asset] = []
            if !assetIds.isEmpty {
                loadedAssets = try await supabase.from("asset")
                    .select()
                    .in("id_asset", values: assetIds)
                    .execute()
                    .value
            }
            transactions = Self.sorted(rows)
            assets = Dictionary(uniqueKeysWithValues: loadedAssets.map { ($0.id, $0) })
            hasLoaded = true
        } catch where error.isCancellation {
            // Zrušené načítání není chyba – zůstanou dříve načtené transakce.
        } catch {
            loadError = TransactionError(error).localizedDescription
        }
    }

    // Transakce jednoho účtu, nejnovější nahoře.
    func transactions(inPortfolio portfolioId: Int) -> [Transaction] {
        transactions.filter { $0.portfolioId == portfolioId }
    }

    // Aktivum transakce, nebo nil u poplatku bez aktiva.
    func asset(for transaction: Transaction) -> Asset? {
        transaction.assetId.flatMap { assets[$0] }
    }

    // MARK: - Změny

    // Uloží novou transakci. asset je aktivum z formuláře – přidá se mezi známá aktiva,
    // aby šel nový řádek hned zobrazit s názvem.
    func create(_ input: TransactionInput, asset: Asset?) async throws {
        do {
            let created: Transaction = try await supabase.from("transaction")
                .insert(input)
                .select()
                .single()
                .execute()
                .value
            remember(asset)
            transactions = Self.sorted(transactions + [created])
        } catch {
            throw TransactionError(error)
        }
    }

    func update(_ transaction: Transaction, with input: TransactionInput, asset: Asset?) async throws {
        do {
            let updated: Transaction = try await supabase.from("transaction")
                .update(input)
                .eq("id_transaction", value: transaction.id)
                .select()
                .single()
                .execute()
                .value
            remember(asset)
            let others = transactions.filter { $0.id != transaction.id }
            transactions = Self.sorted(others + [updated])
        } catch {
            throw TransactionError(error)
        }
    }

    func delete(_ transaction: Transaction) async throws {
        do {
            try await supabase.from("transaction")
                .delete()
                .eq("id_transaction", value: transaction.id)
                .execute()
            transactions.removeAll { $0.id == transaction.id }
        } catch {
            throw TransactionError(error)
        }
    }

    // Po smazání účtu: jeho transakce smazala databáze (ON DELETE CASCADE),
    // tady se jen odeberou z paměti.
    func forgetTransactions(inPortfolio portfolioId: Int) {
        transactions.removeAll { $0.portfolioId == portfolioId }
    }

    // MARK: - Pomocné funkce

    private func remember(_ asset: Asset?) {
        if let asset {
            assets[asset.id] = asset
        }
    }

    // Nejnovější obchod nahoře, při stejném dni naposledy zapsaná transakce.
    static func sorted(_ transactions: [Transaction]) -> [Transaction] {
        transactions.sorted { first, second in
            if first.tradeDate != second.tradeDate {
                return first.tradeDate > second.tradeDate
            }
            return first.createdAt > second.createdAt
        }
    }
}

// Chyby při práci s transakcemi, každá se srozumitelnou českou hláškou.
enum TransactionError: LocalizedError {
    case offline   // chyba sítě
    case unknown   // cokoli jiného

    init(_ error: Error) {
        if let error = error as? TransactionError {
            self = error
        } else {
            self = error is URLError ? .offline : .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .unknown: return "Něco se nepovedlo. Zkuste to prosím znovu."
        }
    }
}
