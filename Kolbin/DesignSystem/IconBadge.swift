import SwiftUI

// Velká ikona nad nadpisem (Ověření e-mailu, Zapomenuté heslo, Bez připojení…):
// tmavě modré kolečko, světlý lem a kolem jemný čárkovaný kruh – podle Figmy.
// Je jen ozdobná, VoiceOver ji přeskočí a přečte nadpis pod ní.
struct IconBadge: View {
    let systemImage: String

    var body: some View {
        Image(systemName: systemImage)
            .font(.system(size: 30, weight: .medium))
            .foregroundStyle(Color(.textOnBrand))
            .frame(width: 80, height: 80)
            .background(Color(.bgBrand), in: Circle())
            .padding(18)
            .background(Color(.bgBrandSoft), in: Circle())
            .padding(17)
            .overlay {
                Circle()
                    .strokeBorder(Color(.borderStrong), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
            .accessibilityHidden(true)
    }
}
