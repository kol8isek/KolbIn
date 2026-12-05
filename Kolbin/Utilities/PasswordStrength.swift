import Foundation

// Síla nového hesla pro ukazatel pod polem Heslo (registrace a nové heslo).
// Pravidla jsou podle Figmy: aspoň 8 znaků, číslo a velké písmeno.
// Stejná pravidla musí platit i na serveru (nastavení hesla v administraci Supabase).
// Server počítá jen písmena a–z, A–Z a číslice 0–9 (znaky ASCII), písmena s háčky a čárkami
// v hesle být můžou, ale povinné velké nebo malé písmeno nenahradí.
struct PasswordStrength {
    let password: String

    enum Level {
        case empty    // nic nenapsáno
        case weak     // splněno nejvýš jedno pravidlo
        case medium   // splněna dvě pravidla
        case strong   // splněna všechna povinná pravidla
        case tooLong  // delší, než server dovolí
    }

    // Server ukládá heslo jako hash (bcrypt), který bere nejvýš 72 bajtů. Delší heslo
    // odmítne. Písmeno s háčkem nebo čárkou zabere 2 bajty, proto se počítají bajty
    // v kódování UTF-8, ne znaky.
    static let maximumBytes = 72

    var hasMinimumLength: Bool { password.count >= 8 }
    var hasDigit: Bool { password.contains { $0.isASCII && $0.isNumber } }
    var hasUppercase: Bool { password.contains { $0.isASCII && $0.isUppercase } }
    var hasLowercase: Bool { password.contains { $0.isASCII && $0.isLowercase } }
    // Bonus navíc: delší heslo nebo zvláštní znak (rozsvítí čtvrtý dílek ukazatele).
    var hasBonus: Bool { password.count >= 12 || password.contains { !$0.isLetter && !$0.isNumber } }

    var isTooLong: Bool { password.utf8.count > Self.maximumBytes }

    // Heslo jde použít, když splňuje všechna povinná pravidla a není moc dlouhé.
    // Malé písmeno vyžaduje server; v nápovědě není, protože ho má skoro každé heslo.
    var meetsRequirements: Bool {
        hasMinimumLength && hasDigit && hasUppercase && hasLowercase && !isTooLong
    }

    // Kolik ze čtyř dílků ukazatele svítí.
    var filledSegments: Int {
        [hasMinimumLength, hasDigit, hasUppercase, hasBonus].filter { $0 }.count
    }

    var level: Level {
        if password.isEmpty { return .empty }
        if isTooLong { return .tooLong }
        if meetsRequirements { return .strong }
        let required = [hasMinimumLength, hasDigit, hasUppercase].filter { $0 }.count
        return required >= 2 ? .medium : .weak
    }
}
