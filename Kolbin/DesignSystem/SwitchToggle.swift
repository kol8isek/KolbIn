import SwiftUI

// Přepínač (vypínač) z Figmy, např. „Face ID“ v nastavení zabezpečení.
// Je to systémový Toggle, jen v barvě chart/2 z návrhu. Díky tomu se chová
// jako každý přepínač v iOS: jde přetáhnout prstem a přečte ho VoiceOver.
struct SwitchToggle: View {
    let title: String   // název přečte VoiceOver, na obrazovce se nezobrazuje
    @Binding var isOn: Bool

    var body: some View {
        Toggle(title, isOn: $isOn)
            .labelsHidden()
            .tint(Color(.chart2))
    }
}
