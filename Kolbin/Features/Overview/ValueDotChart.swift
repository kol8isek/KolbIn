import SwiftUI

// Graf hodnoty z teček podle Figmy (karta Celková hodnota na Přehledu).
// Každý sloupec je jeden den grafu a skládá se z deseti vodorovných čárek. Počet
// vyplněných čárek ukazuje hodnotu: nejnižší hodnota období má dvě, nejvyšší všech deset.
// Horní dvě vyplněné čárky jsou bílé – u posledního sloupce (dneška) světle modré –,
// zbytek vyplněné části je poloprůhledný a prázdná místa jsou jen naznačená.
// Graf leží na tmavě modré ploše značky, proto má pevné barvy.
struct ValueDotChart: View {
    let values: [Decimal]   // hodnota v každém sloupci, od nejstaršího
    let labels: [String?]   // popisek pod sloupcem (nil = bez popisku)

    // Kolik čárek má sloupec.
    static let rows = 10

    // Velikost textu nastavená v telefonu (Dynamic Type).
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let levels = Self.levels(for: values)
        // Při mnoha sloupcích (měsíc po dnech) jsou mezery užší.
        let spacing: CGFloat = values.count > 16 ? 3 : 6
        // Při větším písmu by se popisky překrývaly, proto je jen každý druhý.
        let shownLabels = dynamicTypeSize > .large ? Self.everySecond(labels) : labels

        VStack(spacing: 10) {
            HStack(spacing: spacing) {
                ForEach(levels.indices, id: \.self) { index in
                    column(level: levels[index], isToday: index == levels.count - 1)
                }
            }
            HStack(spacing: spacing) {
                ForEach(shownLabels.indices, id: \.self) { index in
                    Text(shownLabels[index] ?? "")
                        .textStyle(.smallBold)
                        // Popisky rostou s písmem jen do určité velikosti, víc se pod sloupce nevejde.
                        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                        .foregroundStyle(.white.opacity(0.85))
                        .lineLimit(1)
                        // Popisek bývá širší než úzký sloupec: fixedSize mu nechá celou šířku
                        // a minWidth 0 dovolí, aby přesahoval na obě strany a sloupce se neposunuly.
                        .fixedSize()
                        .frame(minWidth: 0, maxWidth: .infinity)
                }
            }
        }
    }

    // Jeden sloupec: čárky odshora dolů, řádek 1 je nejspodnější.
    private func column(level: Int, isToday: Bool) -> some View {
        VStack(spacing: 3) {
            ForEach((1...Self.rows).reversed(), id: \.self) { row in
                Capsule()
                    .fill(color(row: row, level: level, isToday: isToday))
                    .frame(height: 4)
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func color(row: Int, level: Int, isToday: Bool) -> Color {
        if row > level {
            return .white.opacity(0.1)                  // nad hodnotou – prázdné místo
        } else if row > level - 2 {
            return isToday ? Color(.chart3) : .white    // horní dvě vyplněné čárky
        } else {
            return .white.opacity(0.3)                  // zbytek vyplněné části
        }
    }

    // Nechá jen každý druhý popisek, počítáno od konce, aby dnešní zůstal.
    static func everySecond(_ labels: [String?]) -> [String?] {
        var kept = labels
        var count = 0
        for index in labels.indices.reversed() where labels[index] != nil {
            if count % 2 == 1 {
                kept[index] = nil
            }
            count += 1
        }
        return kept
    }

    // Kolik čárek je ve sloupci vyplněných (0 až rows). Nejnižší kladná hodnota má 2,
    // nejvyšší rows, ostatní poměrně mezi nimi. Nula (před prvním nákupem) je prázdný
    // sloupec. Když jsou všechny hodnoty stejné, sloupce jsou vyplněné do poloviny.
    static func levels(for values: [Decimal], rows: Int = rows) -> [Int] {
        let positive = values.filter { $0 > 0 }
        guard let low = positive.min(), let high = positive.max() else {
            return values.map { _ in 0 }
        }
        return values.map { value in
            guard value > 0 else { return 0 }
            guard high > low else { return rows / 2 }
            // Podíl 0…1 mezi nejnižší a nejvyšší hodnotou. Double jen kvůli zaokrouhlení
            // na celé čárky – s penězi se tu už nepočítá.
            let share = NSDecimalNumber(decimal: (value - low) / (high - low)).doubleValue
            return 2 + Int((share * Double(rows - 2)).rounded())
        }
    }
}

#Preview {
    ValueDotChart(values: [100, 120, 120, 135, 125, 150, 140, 155, 155, 165, 180, 190],
                  labels: ["Led", "Úno", "Bře", "Dub", "Kvě", "Čvn", "Čvc", "Srp", "Zář", "Říj", "Lis", "Pro"])
        .padding(20)
        .background { BrandBackground() }
}
