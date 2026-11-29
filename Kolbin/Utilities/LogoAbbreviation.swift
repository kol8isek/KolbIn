import Foundation

// Zkratka do kolečka s logem brokera nebo účtu:
//     „XTB“ → „XTB“, „Trading 212“ → „T212“, „Interactive Brokers“ → „IB“, „Coinbase“ → „C“.
// Krátký název (nejvýš 4 znaky, jedno slovo) zůstane celý. Jinak se vezme první písmeno
// každého slova, číslo zůstane celé. Zkratka má nejvýš 4 znaky, aby se do kolečka vešla.
func logoAbbreviation(for name: String) -> String {
    let words = name.split(separator: " ")
    guard !words.isEmpty else { return "?" }

    if words.count == 1 && name.count <= 4 {
        return name.uppercased()
    }

    let parts = words.map { word -> String in
        // Číslo (např. „212“) zůstane celé, ze slova se vezme první písmeno.
        if word.allSatisfy(\.isNumber) {
            return String(word)
        }
        return String(word.prefix(1)).uppercased()
    }
    return String(parts.joined().prefix(4))
}
