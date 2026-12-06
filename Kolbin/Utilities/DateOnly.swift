import Foundation

// Datum bez času – sloupce typu date v databázi (trade_date, price_date, rate_date).
// Databáze je posílá jako text „2026-10-21“.
//
// Den se v aplikaci uloží jako půlnoc v pevné časové zóně UTC a v té samé zóně se
// i zobrazuje a vybírá. Kdyby se text převáděl v zóně telefonu a zobrazoval jinde
// (nebo naopak), datum by se mohlo posunout o den.
enum DateOnly {
    // Kalendář s pevnou zónou UTC, ve kterém se dny převádějí.
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    // „2026-10-21“ → datum. Vrátí nil, když text není platné datum (např. „2026-02-30“).
    static func date(from text: String) -> Date? {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let components = DateComponents(year: parts[0], month: parts[1], day: parts[2])
        // isValidDate odmítne neexistující den, jinak by kalendář 30. 2. přepočítal na březen.
        guard components.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: components)
    }

    // Načte sloupec typu date z řádku databáze. Neplatné datum je chyba převodu.
    // Používají ho modely, které mají vlastní init(from:) (Transaction, PricePoint, ExchangeRate).
    static func decode<Key: CodingKey>(from container: KeyedDecodingContainer<Key>, forKey key: Key) throws -> Date {
        let text = try container.decode(String.self, forKey: key)
        guard let date = date(from: text) else {
            throw DecodingError.dataCorruptedError(forKey: key, in: container,
                                                   debugDescription: "Neplatné datum \(text)")
        }
        return date
    }

    // Datum → „2026-10-21“ pro databázi. Čísla se tu skládají ručně, protože jde
    // o pevný formát pro server, ne o text pro uživatele.
    static func string(from date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    // Dnešní den podle telefonu jako datum v pevné zóně (výchozí datum obchodu).
    // Kalendář je gregoriánský v zóně telefonu. Calendar.current by mohl být i jiný
    // (v buddhistickém kalendáři je rok 2569).
    static var today: Date {
        day(of: Date())
    }

    // Den, ve kterém okamžik nastal podle zóny telefonu, jako datum v pevné zóně.
    // Ceny během dne (graf 1D) mají přesný čas, transakce a kurzy jen den.
    static func day(of moment: Date) -> Date {
        let local = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: moment)
        return calendar.date(from: local) ?? moment
    }

    // MARK: - Zobrazení (podle nastavení telefonu, v pevné zóně)

    // „21. 10. 2026“
    static func formatted(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .numeric, time: .omitted, timeZone: .gmt))
    }

    // „21. 10.“ – v seznamu transakcí, kde je rok v nadpisu měsíce.
    static func dayAndMonth(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).day().month(.defaultDigits))
    }

    // „Lis“ – zkrácený název měsíce pod sloupcem grafu, s velkým písmenem jako ve Figmě.
    // Šablona „LLL“ dá samostatný tvar měsíce („lis“, anglicky „Nov“).
    static func shortMonth(_ date: Date, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("LLL")
        let text = formatter.string(from: date)
        return text.prefix(1).uppercased(with: locale) + text.dropFirst()
    }

    // „2025“ – rok pod sloupcem grafu.
    static func year(_ date: Date, locale: Locale = .current) -> String {
        date.formatted(Date.FormatStyle(locale: locale, timeZone: .gmt).year())
    }

    // „Říjen 2026“ – nadpis měsíce. Šablona „yMMMM“ dá v češtině 1. pád („říjen“,
    // ne „října“), první písmeno se zvětší.
    static func monthTitle(_ date: Date, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = .gmt
        formatter.setLocalizedDateFormatFromTemplate("yMMMM")
        let text = formatter.string(from: date)
        return text.prefix(1).uppercased(with: locale) + text.dropFirst()
    }
}
