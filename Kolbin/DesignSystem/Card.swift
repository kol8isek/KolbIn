import SwiftUI

// Karta: plocha v barvě bg/surface se zaoblením 24 a jemným stínem.
// Do karty se vkládá libovolný obsah:
//
//     Card {
//         Text("Celková hodnota")
//         Text("1 248 530 Kč")
//     }
//
// Řádky aktiv a řádky nastavení mají vlastní okraje, proto se pro jejich
// seznam použije karta bez okrajů a mezer: Card(padding: 0, spacing: 0) { … }
struct Card<Content: View>: View {
    var padding: CGFloat = 16   // vnitřní okraj
    var spacing: CGFloat = 12   // mezera mezi prvky uvnitř
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            content
        }
        .padding(padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            // Stín patří jen podkladu karty, ne textům uvnitř.
            RoundedRectangle(cornerRadius: 24)
                .fill(Color(.bgSurface))
                .cardShadow()
        }
    }
}
