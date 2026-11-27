import SwiftUI

// Logo aplikace z Figmy: zaoblený čtverec s tmavě modrým přechodem a třemi
// sloupci teček, které rostou zleva doprava jako sloupcový graf.
// Kreslí se přímo ve SwiftUI, takže je ostré v jakékoli velikosti.
// Všechny rozměry jsou poměrem k velikosti loga (změřené z návrhu).
//
//     AppLogo(size: 56)
//         .floatingShadow()   // na světlém pozadí s plovoucím stínem, jako ve Figmě
struct AppLogo: View {
    var size: CGFloat = 64

    // Kolik teček má který sloupec a jak jsou průhledné (levý sloupec je nejtlumenější).
    private let columns: [(dots: Int, opacity: Double)] = [(2, 0.5), (3, 0.78), (4, 1)]

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.28)
            .fill(
                LinearGradient(
                    colors: [Color(.logoGradientStart), Color(.logoGradientEnd)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .overlay {
                // Sloupce jsou zarovnané dolů, takže tvoří stoupající schody.
                HStack(alignment: .bottom, spacing: size * 0.08) {
                    ForEach(columns.indices, id: \.self) { index in
                        VStack(spacing: size * 0.045) {
                            ForEach(0..<columns[index].dots, id: \.self) { _ in
                                Capsule()
                                    .fill(.white.opacity(columns[index].opacity))
                                    .frame(width: size * 0.107, height: size * 0.071)
                            }
                        }
                    }
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
