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

    // Číslo → text do pole formuláře podle nastavení telefonu, bez mezer mezi tisíci:
    // 232.15 → „232,15“. Zobrazí až 8 desetinných míst (tolik jich ukládá databáze).
    static func text(_ value: Decimal, locale: Locale = .current) -> String {
        value.formatted(.number.locale(locale).grouping(.never).precision(.fractionLength(0...8)))
    }
}
