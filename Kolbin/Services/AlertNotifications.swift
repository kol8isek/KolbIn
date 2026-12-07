import BackgroundTasks
import Foundation
import UserNotifications

// Notifikace cenových upozornění a jejich kontrola na pozadí.
//
// Notifikace jsou místní (lokální): posílá je sám telefon, žádný server. Aby přišly
// i při zavřené aplikaci, iOS aplikaci občas krátce spustí na pozadí (BGAppRefreshTask).
// Aplikace v tu chvíli zkontroluje ceny a splněná upozornění oznámí. Jak často
// to iOS udělá, rozhoduje samo – nejdřív za 15 minut, podle toho, jak často uživatel
// aplikaci používá, klidně i za pár hodin. Když uživatel aplikaci zavře přejetím
// v přepínači aplikací, iOS ji na pozadí nespouští, dokud ji zase neotevře.
enum AlertNotifications {
    // Název úlohy na pozadí. Stejný musí být v Info.plist (BGTaskSchedulerPermittedIdentifiers).
    static let backgroundTaskId = "io.github.kol8isek.portfolio.kontrola-upozorneni"

    // Nejdřív za jak dlouho má iOS kontrolu na pozadí spustit. Ceny na serveru jsou
    // čerstvé 15 minut, častější kontrola by nic nového nepřinesla.
    static let backgroundInterval: TimeInterval = 15 * 60

    // MARK: - Povolení

    // Zeptá se uživatele, jestli smí aplikace posílat notifikace. Systémové okno
    // se ukáže jen poprvé, potom iOS rovnou vrátí dřívější odpověď.
    static func requestPermission() async -> Bool {
        let granted = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
        return granted ?? false
    }

    // Zakázal uživatel notifikace (v systémovém okně nebo později v Nastavení)?
    static func areDenied() async -> Bool {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }

    // MARK: - Odeslání

    // Pošle notifikaci hned. Identifikátor podle upozornění: stejné upozornění tak
    // nikdy nemá dvě notifikace.
    static func send(alertId: Int, title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // trigger nil = doručit hned.
        let request = UNNotificationRequest(identifier: "cenove-upozorneni-\(alertId)", content: content,
                                            trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }

    // Po odhlášení: notifikace s cenami předchozího uživatele zmizí z Oznamovacího centra.
    static func removeAll() {
        let center = UNUserNotificationCenter.current()
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
    }

    // MARK: - Kontrola na pozadí

    // Požádá iOS o další kontrolu na pozadí. Nová žádost nahradí předchozí.
    // V simulátoru úlohy na pozadí nefungují a submit skončí chybou – to nevadí,
    // upozornění se tam kontrolují aspoň při otevření aplikace.
    static func scheduleBackgroundCheck() {
        let request = BGAppRefreshTaskRequest(identifier: backgroundTaskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: backgroundInterval)
        try? BGTaskScheduler.shared.submit(request)
    }

    // Zruší naplánovanou kontrolu (žádné upozornění nečeká, nebo se uživatel odhlásil).
    static func cancelBackgroundCheck() {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: backgroundTaskId)
    }

    // Kontrola, kterou spustí iOS na pozadí (MainApp, backgroundTask). Obrazovky
    // a jejich služby v tu chvíli nemusí existovat, proto si vytvoří vlastní.
    @MainActor
    static func checkInBackground() async {
        // Nikdo není přihlášený – není co kontrolovat.
        guard supabase.auth.currentSession != nil else { return }
        let service = PriceAlertService()
        await service.load()
        if service.hasLoaded {
            await service.check(marketData: MarketDataService())
        }
        // Další kontrola, dokud nějaké upozornění čeká. Když se upozornění nenačetla
        // (bez internetu), zkusí se to příště znovu.
        if !service.hasLoaded || service.hasWaitingAlerts {
            scheduleBackgroundCheck()
        }
    }
}

// Co dělat s notifikací, která přijde, když je aplikace otevřená. Bez tohoto
// „delegáta“ by ji iOS nezobrazilo vůbec. Nastavuje ho MainApp při spuštění.
// NSObject: rozhraní UNUserNotificationCenterDelegate pochází z Objective-C.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()

    // I v otevřené aplikaci se notifikace ukáže nahoře jako banner, se zvukem
    // a zůstane v Oznamovacím centru.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
}
