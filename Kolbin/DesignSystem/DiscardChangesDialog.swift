import SwiftUI

// Otázka „Zahodit změny?“ při zavírání rozepsaného formuláře (transakce, účet).
// Formulář ji ukáže po klepnutí na Zrušit, když uživatel něco změnil, aby rozepsané
// údaje nezmizely jedním klepnutím:
//
//     .discardChangesDialog(isPresented: $isConfirmingDiscard) { dismiss() }
//
// Stažení formuláře dolů je s neuloženými změnami vypnuté (interactiveDismissDisabled),
// takže se formulář zavře jen přes tuhle otázku.
extension View {
    func discardChangesDialog(isPresented: Binding<Bool>, onDiscard: @escaping () -> Void) -> some View {
        confirmationDialog("Zahodit změny?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Zahodit změny", role: .destructive, action: onDiscard)
            Button("Pokračovat v úpravách", role: .cancel) {}
        } message: {
            Text("Rozepsané údaje se neuloží.")
        }
    }
}
