import SwiftUI

// Textové styly z Figmy (část Typografie v design systému).
// Ve Figmě je písmo Inter jen proto, že se tam SF Pro nevykresluje.
// V aplikaci je systémové písmo SF Pro ve stejné velikosti a tloušťce.
//
// Velikosti z Figmy platí pro výchozí velikost textu v telefonu. Když si uživatel
// v Nastavení → Zpřístupnění zvětší písmo (Dynamic Type), texty se zvětší s ním.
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

    // Velikost písma v bodech při výchozí velikosti textu v telefonu.
    var size: CGFloat {
        switch self {
        case .numberHero: return 40
        case .numberLarge: return 32
        case .heading1: return 30
        case .heading2: return 22
        case .heading3: return 18
        case .textBold, .textRegular: return 16
        case .descriptionBold, .descriptionRegular: return 14
        case .smallBold, .smallRegular: return 12
        // Ve Figmě 10 bodů, Apple ale doporučuje na iPhonu nejméně 11.
        case .microBold: return 11
        case .keypad: return 32
        }
    }

    var weight: Font.Weight {
        switch self {
        case .numberHero, .numberLarge, .heading1: return .bold
        case .heading2, .heading3, .textBold, .descriptionBold, .smallBold, .microBold: return .semibold
        case .textRegular, .descriptionRegular, .smallRegular: return .regular
        case .keypad: return .light
        }
    }

    // Systémový styl s podobnou velikostí. Podle něj iOS pozná, jak moc má písmo
    // zvětšit: velké titulky rostou méně než běžný text, aby se vešly na displej.
    var relativeTo: Font.TextStyle {
        switch self {
        case .numberHero, .numberLarge, .keypad: return .largeTitle
        case .heading1: return .title
        case .heading2: return .title2
        case .heading3: return .title3
        case .textBold, .textRegular: return .callout
        case .descriptionBold, .descriptionRegular: return .subheadline
        case .smallBold, .smallRegular: return .caption
        case .microBold: return .caption2
        }
    }

    // Čísla mají všechny číslice stejně široké, aby částky pod sebou lícovaly
    // a při změně hodnoty neposkakovaly.
    var usesMonospacedDigits: Bool {
        switch self {
        case .numberHero, .numberLarge, .keypad: return true
        default: return false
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
        case .heading3: return 2.5                              // 18 / 24
        case .textBold, .textRegular: return 3                  // 16 / 22
        case .descriptionBold, .descriptionRegular: return 2.3  // 14 / 19
        case .smallBold, .smallRegular: return 1.7              // 12 / 16
        default: return 0
        }
    }
}

// Modifikátor, který textu nastaví písmo, prostrkání a řádkování podle stylu.
private struct TextStyleModifier: ViewModifier {
    let style: TextStyle

    // @ScaledMetric přepočítá velikost písma podle velikosti textu, kterou má uživatel
    // nastavenou v telefonu. Při výchozím nastavení zůstane přesně jako ve Figmě.
    @ScaledMetric private var size: CGFloat

    init(style: TextStyle) {
        self.style = style
        // Počáteční hodnota a systémový styl, podle kterého se písmo zvětšuje.
        _size = ScaledMetric(wrappedValue: style.size, relativeTo: style.relativeTo)
    }

    func body(content: Content) -> some View {
        let font = Font.system(size: size, weight: style.weight)
        return content
            .font(style.usesMonospacedDigits ? font.monospacedDigit() : font)
            .tracking(style.tracking)
            .lineSpacing(style.lineSpacing)
    }
}

// Modifikátor pro ikony SF Symbols, které mají růst spolu s textem
// (šipky, oko u hesla), aby zůstaly čitelné i při velkém písmu.
private struct ScaledIconModifier: ViewModifier {
    let weight: Font.Weight
    @ScaledMetric private var size: CGFloat

    init(size: CGFloat, weight: Font.Weight) {
        self.weight = weight
        _size = ScaledMetric(wrappedValue: size, relativeTo: .body)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: weight))
    }
}

extension View {
    // Nastaví textu písmo, prostrkání i řádkování podle zvoleného stylu najednou.
    func textStyle(_ style: TextStyle) -> some View {
        modifier(TextStyleModifier(style: style))
    }

    // Velikost a tloušťka ikony SF Symbols, která roste s velikostí textu.
    func iconFont(size: CGFloat, weight: Font.Weight = .regular) -> some View {
        modifier(ScaledIconModifier(size: size, weight: weight))
    }
}

// Číslo, které se při změně plynule protočí na novou hodnotu (jako počítadlo).
// Protočí se jen tehdy, když se hodnota změní uvnitř animace (withAnimation).
// Když má uživatel zapnuté Omezit pohyb, stará hodnota se do nové jen prolne.
private struct NumberTransitionModifier: ViewModifier {
    let value: Decimal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        // Hodnota jako Double slouží jen k tomu, aby se číslice točily správným směrem
        // (nahoru při růstu, dolů při poklesu); s penězi se tu nepočítá.
        content.contentTransition(
            reduceMotion ? .opacity : .numericText(value: NSDecimalNumber(decimal: value).doubleValue)
        )
    }
}

extension View {
    func numberTransition(value: Decimal) -> some View {
        modifier(NumberTransitionModifier(value: value))
    }
}
