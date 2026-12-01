import Foundation

extension Error {
    // Zrušené načítání: obrazovka se zavřela, nebo SwiftUI přerušilo úlohu (třeba obnovení
    // stažením dolů). Pro uživatele to není chyba, hláška se proto neukazuje.
    var isCancellation: Bool {
        self is CancellationError || (self as? URLError)?.code == .cancelled
    }
}
