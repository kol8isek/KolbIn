import SwiftUI

// Textové styly z Figmy (část Typografie v design systému).
// Ve Figmě je písmo Inter jen proto, že se tam SF Pro nevykresluje.
// V aplikaci je systémové písmo SF Pro ve stejné velikosti a tloušťce.
//
// Použití: Text("Přehled").textStyle(.heading1)
enum TextStyle {
    case numberHero          // Číslo/Hero – celková hodnota portfolia
    case numberLarge         // Číslo/Velké
    case heading1            // Titulek/1 – nadpis obrazovky
    case heading2            // Titulek/2
    case heading3            // Titulek/3 – nadpis sekce
    case textBold            // Text/Tučný
    case textRegular         // Text/Běžný
    case descriptionBold     // Popis/Tučný
    case descriptionRegular  // Popis/Běžný
    case smallBold           // Drobný/Tučný
    case smallRegular        // Drobný/Běžný
    case microBold           // Mikro/Tučný
    case keypad              // Klávesnice – číslice při zadávání PINu

    var font: Font {
        switch self {
        // Čísla mají všechny číslice stejně široké (monospacedDigit),
        // aby částky pod sebou lícovaly a při změně hodnoty neposkakovaly.
        case .numberHero: return .system(size: 40, weight: .bold).monospacedDigit()
        case .numberLarge: return .system(size: 32, weight: .bold).monospacedDigit()
        case .heading1: return .system(size: 30, weight: .bold)
        case .heading2: return .system(size: 22, weight: .semibold)
        case .heading3: return .system(size: 18, weight: .semibold)
        case .textBold: return .system(size: 16, weight: .semibold)
        case .textRegular: return .system(size: 16, weight: .regular)
        case .descriptionBold: return .system(size: 14, weight: .semibold)
        case .descriptionRegular: return .system(size: 14, weight: .regular)
        case .smallBold: return .system(size: 12, weight: .semibold)
        case .smallRegular: return .system(size: 12, weight: .regular)
        case .microBold: return .system(size: 10, weight: .semibold)
        case .keypad: return .system(size: 32, weight: .light).monospacedDigit()
        }
    }

    // Prostrkání písmen (tracking) v bodech. Velká čísla a titulky ho mají
    // ve Figmě mírně zúžené, u menších stylů ho design systém vynechává.
    var tracking: CGFloat {
        switch self {
        case .numberHero: return -1.2
        case .numberLarge: return -0.8
        case .heading1: return -0.6
        case .heading2: return -0.3
        default: return 0
        }
    }

    // Mezera navíc mezi řádky víceřádkového textu.
    // Figma udává výšku řádku (např. 22 bodů u písma 16), systémové písmo
    // má přirozenou výšku řádku asi 1,19 × velikost (16 → 19,1 bodu).
    // Rozdíl se doplní jako řádkování, aby odstavce vypadaly jako ve Figmě.
    var lineSpacing: CGFloat {
        switch self {
        case .heading3: return 2.5            // 18 / 24
        case .textBold, .textRegular: return 3 // 16 / 22
        case .descriptionBold, .descriptionRegular: return 2.3 // 14 / 19
        case .smallBold, .smallRegular: return 1.7 // 12 / 16
        default: return 0
        }
    }
}

extension View {
    // Nastaví textu písmo, prostrkání i řádkování podle zvoleného stylu najednou.
    func textStyle(_ style: TextStyle) -> some View {
        self
            .font(style.font)
            .tracking(style.tracking)
            .lineSpacing(style.lineSpacing)
    }
}
