import SwiftUI

// Stíny z Figmy. Figma udává rozostření (blur), SwiftUI poloměr (radius),
// který odpovídá polovině rozostření – proto jsou tu hodnoty poloviční.
// V tmavém režimu stín na černém pozadí skoro není vidět, a to nevadí.
extension View {
    // Stín/Karta: široký jemný stín v barvě značky a pod ním drobný černý,
    // který kartu „přilepí“ k podkladu.
    func cardShadow() -> some View {
        self
            .shadow(color: Color(.bgBrand).opacity(0.06), radius: 10, x: 0, y: 6)
            .shadow(color: .black.opacity(0.04), radius: 1.5, x: 0, y: 1)
    }

    // Stín/Plovoucí: výraznější stín pro prvky, které „plavou“ nad obsahem (např. logo).
    func floatingShadow() -> some View {
        self.shadow(color: Color(.bgBrand).opacity(0.16), radius: 18, x: 0, y: 14)
    }
}
