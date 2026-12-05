import Foundation
import Observation
import Supabase

// Služba pro účty (tabulka portfolio) a seznam brokerů.
//
// Data čte a zapisuje přímo do databáze přes supabase-swift. Kdo vidí který řádek,
// hlídají pravidla RLS v databázi, proto se tu nikde nefiltruje podle uživatele.
// Službu vytváří MainTabView, takže po odhlášení zanikne i s daty předchozího uživatele.
@MainActor
@Observable
final class PortfolioService {
    // Účty seřazené podle sort_order, stejné pořadí podle data založení.
    private(set) var portfolios: [Portfolio] = []
    // Číselník brokerů pro výběr ve formuláři a logo na kartě.
    private(set) var brokers: [Broker] = []
    // Už se data aspoň jednou načetla?
    private(set) var hasLoaded = false
    // Chyba posledního načtení (česká hláška). Obrazovka ji po zobrazení vynuluje.
    var loadError: String?

    init() {}

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    init(portfolios: [Portfolio], brokers: [Broker]) {
        self.portfolios = portfolios
        self.brokers = brokers
        self.hasLoaded = true
    }

    // MARK: - Načtení

    // Načte účty i brokery. Oba dotazy běží souběžně (async let) a čeká se na oba.
    func load() async {
        loadError = nil
        do {
            async let portfolioRows: [Portfolio] = supabase.from("portfolio")
                .select()
                .order("sort_order")
                .order("created_at")
                .execute()
                .value
            async let brokerRows: [Broker] = supabase.from("broker")
                .select()
                .order("name")
                .execute()
                .value
            portfolios = try await portfolioRows
            brokers = try await brokerRows
            hasLoaded = true
        } catch where error.isCancellation {
            // Zrušené načítání není chyba – zůstanou dříve načtené účty.
        } catch {
            loadError = PortfolioError(error).localizedDescription
        }
    }

    // Broker účtu, nebo nil, když účet žádného brokera ze seznamu nemá.
    func broker(for portfolio: Portfolio) -> Broker? {
        brokers.first { $0.id == portfolio.brokerId }
    }

    // MARK: - Změny

    // Založí účet. Databáze vrátí celý nový řádek (s id a datem založení),
    // ten se přidá na konec seznamu, takže není potřeba načítat všechno znovu.
    func create(_ input: PortfolioInput) async throws {
        do {
            let created: Portfolio = try await supabase.from("portfolio")
                .insert(input)
                .select()
                .single()
                .execute()
                .value
            portfolios.append(created)
        } catch {
            throw PortfolioError(error)
        }
    }

    // Uloží úpravu účtu a v seznamu nahradí starou verzi novou.
    func update(_ portfolio: Portfolio, with input: PortfolioInput) async throws {
        do {
            let updated: Portfolio = try await supabase.from("portfolio")
                .update(input)
                .eq("id_portfolio", value: portfolio.id)
                .select()
                .single()
                .execute()
                .value
            if let index = portfolios.firstIndex(where: { $0.id == portfolio.id }) {
                portfolios[index] = updated
            }
        } catch {
            throw PortfolioError(error)
        }
    }

    // Smaže účet. Jeho transakce smaže databáze sama (ON DELETE CASCADE).
    func delete(_ portfolio: Portfolio) async throws {
        do {
            try await supabase.from("portfolio")
                .delete()
                .eq("id_portfolio", value: portfolio.id)
                .execute()
            portfolios.removeAll { $0.id == portfolio.id }
        } catch {
            throw PortfolioError(error)
        }
    }

    // MARK: - Kontrola formuláře

    // Zkontroluje údaje před uložením. Vrátí českou hlášku, nebo nil, když je vše v pořádku.
    // editingId: id upravovaného účtu (jeho vlastní název se za shodu nepočítá).
    static func validationError(for input: PortfolioInput, existing: [Portfolio], editingId: Int?) -> String? {
        if input.name.isEmpty {
            return "Zadejte název účtu."
        }
        // Limity odpovídají sloupcům v databázi: name varchar(80), note varchar(255).
        // Znaky se počítají jako v databázi (unicodeScalars): emoji s barvou pleti
        // jsou pro ni dva znaky, i když je Swift (count) počítá jako jeden.
        if input.name.unicodeScalars.count > 80 {
            return "Název může mít nejvýš 80 znaků."
        }
        if let note = input.note, note.unicodeScalars.count > 255 {
            return "Popis může mít nejvýš 255 znaků."
        }
        // Stejný název hlídá i databáze. Tady se kontroluje dřív a bez ohledu
        // na velká a malá písmena, aby vedle sebe nebyly účty „XTB“ a „xtb“.
        let isDuplicate = existing.contains { other in
            other.id != editingId && other.name.caseInsensitiveCompare(input.name) == .orderedSame
        }
        if isDuplicate {
            return PortfolioError.duplicateName.localizedDescription
        }
        return nil
    }
}

// Chyby při práci s účty, každá se srozumitelnou českou hláškou.
enum PortfolioError: LocalizedError {
    case duplicateName   // účet s tímto názvem už existuje
    case offline         // chyba sítě
    case unknown         // cokoli jiného

    init(_ error: Error) {
        if let error = error as? PortfolioError {
            self = error
        } else if error is URLError {
            self = .offline
        } else if let error = error as? PostgrestError, error.code == "23505" {
            // 23505 je kód PostgreSQL pro porušení jedinečnosti (unique) – tady název účtu.
            self = .duplicateName
        } else {
            self = .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .duplicateName: return "Účet s tímto názvem už máte. Zvolte jiný název."
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .unknown: return "Něco se nepovedlo. Zkuste to prosím znovu."
        }
    }
}
