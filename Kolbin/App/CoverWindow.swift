import SwiftUI

// Okno nad celou aplikací: ukazuje se v něm obrazovka Odemknutí a kryt v přepínači aplikací.
//
// Proč zvláštní okno: formulář vysunutý zespodu (sheet) a systémová hlášení (alert) kreslí
// iOS nad obrazovkou, ze které se otevřely. Kryt vložený do kořenové obrazovky přes .overlay
// by byl pod nimi, takže by třeba rozepsaná transakce zůstala vidět i v zamčené aplikaci.
// Okno s vyšší úrovní (windowLevel) je nad vším.
//
// SwiftUI takové okno vytvořit neumí, proto je tu UIKit (starší knihovna iOS pro rozhraní):
// UIWindow je okno a UIHostingController do něj vloží obrazovku napsanou ve SwiftUI.
@MainActor
final class CoverWindow {
    // nil = okno není vidět.
    private var window: UIWindow?

    // Ukáže obrazovku přes celou aplikaci. Když už okno něco ukazuje, obsah se vymění.
    func show(_ content: some View) {
        if window == nil {
            window = makeWindow()
        }
        window?.rootViewController = UIHostingController(rootView: content)
        window?.isHidden = false
    }

    // Schová okno, takže je zase vidět aplikace pod ním.
    func hide() {
        window?.isHidden = true
        window = nil
    }

    private func makeWindow() -> UIWindow? {
        // Scéna je plocha aplikace na displeji, do které okno patří (na iPhonu je jediná).
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return nil
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = .alert + 1
        // Tmavý režim: bílé písmo ve stavovém řádku a tmavá systémová okna,
        // která se na modrém pozadí hodí víc.
        window.overrideUserInterfaceStyle = .dark
        // VoiceOver čte jen obsah okna, ne aplikaci pod ním.
        window.accessibilityViewIsModal = true
        return window
    }
}
