import SwiftUI

// Ukazatel postupu v několika krocích – krátké čárky nahoře na obrazovce
// (Nastavení zabezpečení → Vytvoření PINu → Přidání dat). Hotové a aktuální
// kroky jsou modré, zbývající šedé.
//
//     StepProgress(count: 3, current: 1)
struct StepProgress: View {
    let count: Int
    let current: Int   // aktuální krok, počítá se od 1

    var body: some View {
        HStack(spacing: 6) {
            ForEach(1...count, id: \.self) { step in
                Capsule()
                    .fill(step <= current ? Color(.textBrand) : Color(.bgSurface3))
                    .frame(width: 28, height: 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Krok \(current) z \(count)")
    }
}
