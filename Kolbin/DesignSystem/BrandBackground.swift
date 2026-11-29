import SwiftUI

// Pozadí v barvách značky: modrý přechod jako v logu a jemný vzor z teček.
// Je na Úvodu, na obrazovce Odemknutí a na krytu v přepínači aplikací.
// Vyplní celou obrazovku včetně místa pod stavovým řádkem.
//
//     .background { BrandBackground() }
struct BrandBackground: View {
    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(.logoGradientStart), Color(.logoGradientEnd)],
                startPoint: .top,
                endPoint: .bottom
            )
            DotPattern()
        }
        .ignoresSafeArea()
    }
}

// Jemný vzor z teček na modrém pozadí. Tečky jsou vidět vpravo nahoře
// a vlevo dole, uprostřed se ztrácejí (podle Figmy).
private struct DotPattern: View {
    var body: some View {
        // Canvas kreslí přímo do plochy – tady stovky malých koleček v mřížce.
        Canvas { context, size in
            let spacing: CGFloat = 13
            let dotSize: CGFloat = 2.5
            for x in stride(from: spacing / 2, to: size.width, by: spacing) {
                for y in stride(from: spacing / 2, to: size.height, by: spacing) {
                    let dot = CGRect(x: x - dotSize / 2, y: y - dotSize / 2, width: dotSize, height: dotSize)
                    context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.22)))
                }
            }
        }
        // Maska určuje, kde jsou tečky vidět: černá = vidět, průhledná = schované.
        .mask {
            LinearGradient(
                colors: [.black, .clear, .clear, .black.opacity(0.7)],
                startPoint: .topTrailing,
                endPoint: .bottomLeading
            )
        }
        .accessibilityHidden(true)
    }
}
