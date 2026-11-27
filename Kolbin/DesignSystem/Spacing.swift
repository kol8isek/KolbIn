import CoreGraphics

// Mezery, které se opakují na všech obrazovkách (Design/design-system.md, Rozměry).
// Ostatní mezery se berou přímo ze stupnice 2, 4, 6, 8, 10, 12, 14, 16, 20, 24,
// 28, 32, 40, 48, 64, 80 bodů.
enum Spacing {
    // Okraj obsahu zleva a zprava.
    static let screenPadding: CGFloat = 16
    // Mezera mezi sekcemi obrazovky.
    static let sectionSpacing: CGFloat = 16
}
