import SwiftUI

// Vstupní bod aplikace – odtud se aplikace spouští (značka @main).
@main
struct MainApp: App {
    // Služba pro účet vznikne jednou při spuštění. @State zajistí, že ji SwiftUI
    // drží po celou dobu běhu aplikace a nevytvoří ji znovu při překreslení.
    @State private var account = AccountService()
    // Služba pro zámek aplikace (PIN, Face ID) – stejně jako služba pro účet.
    @State private var lock = AppLockService()

    var body: some Scene {
        WindowGroup {
            RootView()
                // Vloží službu do prostředí: každá obrazovka si ji vezme
                // přes @Environment(AccountService.self), nemusí se předávat ručně.
                .environment(account)
                .environment(lock)
        }
    }
}
