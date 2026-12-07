import SwiftUI
import UserNotifications

// Vstupní bod aplikace – odtud se aplikace spouští (značka @main).
@main
struct MainApp: App {
    // Služba pro účet vznikne jednou při spuštění. @State zajistí, že ji SwiftUI
    // drží po celou dobu běhu aplikace a nevytvoří ji znovu při překreslení.
    @State private var account = AccountService()
    // Služba pro zámek aplikace (PIN, Face ID) – stejně jako služba pro účet.
    @State private var lock = AppLockService()

    init() {
        // Notifikace o splněném upozornění se ukáže i tehdy, když je aplikace otevřená
        // (bez delegáta by ji iOS v otevřené aplikaci nezobrazilo).
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // Vloží službu do prostředí: každá obrazovka si ji vezme
                // přes @Environment(AccountService.self), nemusí se předávat ručně.
                .environment(account)
                .environment(lock)
        }
        // Kontrola cenových upozornění na pozadí: iOS aplikaci občas krátce probudí
        // (nejdřív za 15 minut, kdy přesně, rozhoduje systém) a spustí tento blok.
        .backgroundTask(.appRefresh(AlertNotifications.backgroundTaskId)) {
            await AlertNotifications.checkInBackground()
        }
    }
}
