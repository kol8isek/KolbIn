import SwiftUI

// Vstupní bod aplikace – odtud se aplikace spouští (značka @main).
// Zatím jen zobrazí testovací obrazovku. V kroku 0.3 ji nahradí kořenové view,
// které podle přihlášení ukáže Úvod, nebo hlavní obrazovku se záložkami.
@main
struct MainApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
