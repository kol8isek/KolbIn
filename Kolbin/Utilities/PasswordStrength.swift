import Foundation

// Síla nového hesla pro ukazatel pod polem Heslo (registrace a nové heslo).
// Pravidla jsou podle Figmy: aspoň 8 znaků, číslo a velké písmeno.
// Stejná pravidla musí platit i na serveru (nastavení hesla v administraci Supabase).
struct PasswordStrength {
    let password: String

    enum Level {
        case empty   // nic nenapsáno
        case weak    // splněno nejvýš jedno pravidlo
        case medium  // splněna dvě pravidla
        case strong  // splněna všechna povinná pravidla
    }

    var hasMinimumLength: Bool { password.count >= 8 }
    var hasDigit: Bool { password.contains { $0.isNumber } }
    var hasUppercase: Bool { password.contains { $0.isUppercase } }
    var hasLowercase: Bool { password.contains { $0.isLowercase } }
    // Bonus navíc: delší heslo nebo zvláštní znak (rozsvítí čtvrtý dílek ukazatele).
    var hasBonus: Bool { password.count >= 12 || password.contains { !$0.isLetter && !$0.isNumber } }

    // Heslo jde použít, když splňuje všechna povinná pravidla.
    // Malé písmeno vyžaduje server; v nápovědě není, protože ho má skoro každé heslo.
    var meetsRequirements: Bool {
        hasMinimumLength && hasDigit && hasUppercase && hasLowercase
    }

    // Kolik ze čtyř dílků ukazatele svítí.
    var filledSegments: Int {
        [hasMinimumLength, hasDigit, hasUppercase, hasBonus].filter { $0 }.count
    }

    var level: Level {
        if password.isEmpty { return .empty }
        if meetsRequirements { return .strong }
        let required = [hasMinimumLength, hasDigit, hasUppercase].filter { $0 }.count
        return required >= 2 ? .medium : .weak
    }
}
