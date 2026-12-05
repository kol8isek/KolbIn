import Foundation

// Čísla ve formulářích (počet kusů, cena, poplatek). Uživatel píše s desetinnou čárkou
// („232,15“) a hodnota se převede přesně na Decimal – nikdy přes Double, který by
// desetinná čísla zkreslil.
enum DecimalInput {
    // Text → číslo. Povolené jsou číslice, nejvýš jedna desetinná čárka nebo tečka
    // a mezery mezi tisíci. Vrátí nil, když text číslo není (např. „12abc“ nebo „1,2,3“).
    static func parse(_ text: String) -> Decimal? {
        // Mezery mezi tisíci mohou být obyčejné i nezlomitelné (tak je píše formátování čísel).
        let withoutSpaces = text.filter { !$0.isWhitespace }
        let normalized = withoutSpaces.replacingOccurrences(of: ",", with: ".")
        // Celý text musí být číslo: Decimal(string:) by jinak z „12abc“ přečetl 12.
        guard normalized.range(of: #"^\d+(\.\d+)?$"#, options: .regularExpression) != nil else {
            return nil
        }
        // en_US_POSIX: desetinná tečka bez ohledu na jazyk telefonu.
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }

    // Proč se číslo nevejde do sloupce databáze.
    enum SizeProblem: Equatable {
        case tooManyDecimals  // víc desetinných míst, než sloupec uloží
        case tooLarge         // příliš mnoho číslic před desetinnou čárkou
    }

    // Vejde se číslo do sloupce databáze typu numeric(precision, scale)? Takový sloupec
    // uloží nejvýš `scale` desetinných míst a `precision − scale` číslic před čárkou.
    // Delší desetinnou část by databáze potichu zaokrouhlila a velké číslo odmítla,
    // proto formulář čísla zkontroluje předem. Vrátí nil, když se číslo vejde.
    static func sizeProblem(_ value: Decimal, precision: Int, scale: Int) -> SizeProblem? {
        // Zaokrouhlení na `scale` desetinných míst. Když se tím číslo změní,
        // mělo jich víc.
        var original = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &original, scale, .plain)
        if rounded != value {
            return .tooManyDecimals
        }
        // Např. numeric(18,8): před čárkou nejvýš 10 číslic, číslo tedy musí být menší než 10¹⁰.
        if value >= pow(Decimal(10), precision - scale) {
            return .tooLarge
        }
        return nil
    }

    // Číslo → text do pole formuláře podle nastavení telefonu, bez mezer mezi tisíci:
    // 232.15 → „232,15“. Zobrazí až 8 desetinných míst (tolik jich ukládá databáze).
    static func text(_ value: Decimal, locale: Locale = .current) -> String {
        value.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...8)))
    }
}
