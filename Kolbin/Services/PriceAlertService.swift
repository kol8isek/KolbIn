import Foundation
import Observation
import Supabase

// Služba pro cenová upozornění (tabulka price_alert, funkce 10).
//
// Načte upozornění uživatele a aktiva, na která odkazují (aktiva jedním dotazem přes
// .in("id_asset", ...)). Upozornění jde založit, zapnout, vypnout a smazat. Kdo vidí
// který řádek, hlídají pravidla RLS v databázi.
//
// Kontrola (check): zapnutá upozornění porovná s poslední cenou ze serveru. Splněné
// upozornění na serveru vypne a zapíše čas splnění, teprve potom pošle notifikaci –
// takže se neopakuje, ani když upozornění kontroluje druhý telefon téhož uživatele.
// Kontroluje se po přihlášení, při každém návratu do aplikace, po načtení cen
// ve Sledovaných a na pozadí (AlertNotifications.checkInBackground).
//
// Službu vytváří MainTabView, po odhlášení zanikne i s daty.
@MainActor
@Observable
final class PriceAlertService {
    // Všechna upozornění uživatele, od nejnovějšího.
    private(set) var alerts: [PriceAlert] = []
    // Aktiva, na která upozornění odkazují, podle id.
    private(set) var assets: [Int: Asset] = [:]
    private(set) var hasLoaded = false
    // Chyba posledního načtení (česká hláška). Obrazovka ji po zobrazení vynuluje.
    var loadError: String?
    // Zakázal uživatel notifikace v Nastavení? Upozornění pak uvidí jen v aplikaci.
    private(set) var areNotificationsDenied = false

    init() {}

    // Služba rovnou s daty, bez serveru – pro náhledy (#Preview).
    init(alerts: [PriceAlert], assets: [Asset]) {
        self.alerts = alerts
        self.assets = Dictionary(uniqueKeysWithValues: assets.map { ($0.id, $0) })
        self.hasLoaded = true
    }

    // MARK: - Načtení

    // Načte upozornění a potom jejich aktiva (teprve z upozornění je jasné, která to jsou).
    // Upozornění je málo (desítky), proto stačí jeden dotaz bez stránkování.
    func load() async {
        loadError = nil
        do {
            let loadedAlerts: [PriceAlert] = try await supabase.from("price_alert")
                .select()
                .order("created_at", ascending: false)
                .execute()
                .value
            // Set odstraní aktiva, která mají víc upozornění.
            let assetIds = Array(Set(loadedAlerts.map(\.assetId)))
            var loadedAssets: [Asset] = []
            if !assetIds.isEmpty {
                loadedAssets = try await supabase.from("asset")
                    .select()
                    .in("id_asset", values: assetIds)
                    .execute()
                    .value
            }
            alerts = loadedAlerts
            assets = Dictionary(uniqueKeysWithValues: loadedAssets.map { ($0.id, $0) })
            hasLoaded = true
        } catch where error.isCancellation {
            // Zrušené načítání není chyba – zůstanou dříve načtená upozornění.
        } catch {
            loadError = PriceAlertError(error).localizedDescription
        }
    }

    // Zjistí, jestli uživatel notifikace nezakázal (třeba mezitím v Nastavení).
    func refreshNotificationStatus() async {
        areNotificationsDenied = await AlertNotifications.areDenied()
    }

    // MARK: - Dotazy pro obrazovky

    // Upozornění, která se ještě nesplnila (zapnutá i vypnutá) – karty v části Upozornění.
    // Nahoře zapnutá, mezi nimi nejnovější první.
    var pendingAlerts: [PriceAlert] {
        alerts.filter { !$0.isTriggered }
            .sorted { first, second in
                if first.isActive != second.isActive {
                    return first.isActive
                }
                return first.createdAt > second.createdAt
            }
    }

    // Splněná upozornění, naposledy splněné první.
    var triggeredAlerts: [PriceAlert] {
        alerts.filter(\.isTriggered)
            .sorted { ($0.triggeredAt ?? .distantPast) > ($1.triggeredAt ?? .distantPast) }
    }

    // Čeká nějaké upozornění na cenu? Jen tehdy má smysl kontrola na pozadí.
    var hasWaitingAlerts: Bool {
        alerts.contains(where: \.isWaiting)
    }

    // Má aktivum zapnuté upozornění, které čeká na cenu? (Zvonek u firmy ve Sledovaných.)
    func hasWaitingAlert(for assetId: Int) -> Bool {
        alerts.contains { $0.assetId == assetId && $0.isWaiting }
    }

    // Aktiva nesplněných upozornění. Telefon drží jejich ceny stejně jako ceny
    // sledovaných aktiv. nil, dokud se upozornění nenačetla.
    var trackedAssetIds: Set<Int>? {
        hasLoaded ? Set(alerts.filter { !$0.isTriggered }.map(\.assetId)) : nil
    }

    // MARK: - Změny

    // Založí upozornění. Databáze vrátí celý nový řádek (s id a datem), ten se přidá
    // na začátek. Aktivum si služba zapamatuje pro karty a kontrolu.
    func create(_ input: PriceAlertInput, asset: Asset) async throws {
        do {
            let created: PriceAlert = try await supabase.from("price_alert")
                .insert(input)
                .select()
                .single()
                .execute()
                .value
            alerts.insert(created, at: 0)
            assets[asset.id] = asset
        } catch {
            throw PriceAlertError(error)
        }
    }

    // Zapne, nebo vypne upozornění (přepínač na kartě).
    func setActive(_ alert: PriceAlert, isActive: Bool) async throws {
        do {
            let updated: PriceAlert = try await supabase.from("price_alert")
                .update(PriceAlertSwitch(isActive: isActive))
                .eq("id_price_alert", value: alert.id)
                .select()
                .single()
                .execute()
                .value
            replace(updated)
        } catch {
            throw PriceAlertError(error)
        }
    }

    // Smaže upozornění.
    func delete(_ alert: PriceAlert) async throws {
        do {
            try await supabase.from("price_alert")
                .delete()
                .eq("id_price_alert", value: alert.id)
                .execute()
            alerts.removeAll { $0.id == alert.id }
        } catch {
            throw PriceAlertError(error)
        }
    }

    private func replace(_ alert: PriceAlert) {
        if let index = alerts.firstIndex(where: { $0.id == alert.id }) {
            alerts[index] = alert
        }
    }

    // MARK: - Kontrola cen

    // Načte ceny aktiv, jejichž upozornění čekají, a zkontroluje je. Ceny se berou
    // stejně jako u sledovaných aktiv: z telefonu, co je starší než 15 minut, ze serveru
    // (a když chybí i tam, serverová funkce prices). Bez internetu se nic nestane,
    // kontrola proběhne příště.
    func check(marketData: MarketDataService) async {
        let assetIds = Set(alerts.filter(\.isWaiting).map(\.assetId))
        let waitingAssets = assetIds.sorted().compactMap { assets[$0] }
        guard !waitingAssets.isEmpty,
              let prices = try? await marketData.loadWatchlistPrices(for: waitingAssets) else { return }
        await check(prices: prices)
    }

    // Zkontroluje čekající upozornění podle už načtených cen (Sledované si je načítají
    // samy). Každé splněné upozornění na serveru vypne a zapíše čas splnění, ale jen
    // když ho mezitím neoznačil jiný telefon (triggered_at je pořád prázdné). Jen pak
    // pošle notifikaci – stejné upozornění tedy nikdy nepřijde dvakrát.
    func check(prices: WatchlistPrices) async {
        for (alert, price) in PriceAlertCheck.metAlerts(alerts, assets: assets, prices: prices) {
            do {
                let updated: [PriceAlert] = try await supabase.from("price_alert")
                    .update(PriceAlertTriggered(isActive: false, triggeredAt: Date()))
                    .eq("id_price_alert", value: alert.id)
                    .is("triggered_at", value: nil)
                    .select()
                    .execute()
                    .value
                // Prázdná odpověď: upozornění už označil jiný telefon (nebo ho uživatel smazal).
                guard let triggered = updated.first else { continue }
                replace(triggered)
                let body = PriceAlertCheck.notificationBody(direction: alert.direction, target: alert.targetPrice,
                                                            price: price, currency: alert.currency)
                await AlertNotifications.send(alertId: alert.id, title: assets[alert.assetId]?.name ?? "",
                                              body: body)
            } catch {
                // Bez internetu nebo při chybě serveru zůstane upozornění zapnuté
                // a zkontroluje se příště.
            }
        }
    }
}

// Chyby při práci s upozorněními, každá se srozumitelnou českou hláškou.
enum PriceAlertError: LocalizedError {
    case offline   // chyba sítě
    case unknown   // cokoli jiného

    init(_ error: Error) {
        if let error = error as? PriceAlertError {
            self = error
        } else if error is URLError {
            self = .offline
        } else {
            self = .unknown
        }
    }

    var errorDescription: String? {
        switch self {
        case .offline: return "Nejste připojeni k internetu. Připojte se a zkuste to znovu."
        case .unknown: return "Něco se nepovedlo. Zkuste to prosím znovu."
        }
    }
}
