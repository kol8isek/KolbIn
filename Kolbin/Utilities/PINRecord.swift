import CryptoKit
import Foundation

// Výsledek kontroly zadaného PINu.
enum PINCheckResult: Equatable {
    case correct                          // PIN sedí
    case wrong(remainingAttempts: Int)    // PIN nesedí, zbývá ještě několik pokusů
    case tooManyAttempts                  // vyčerpané pokusy – aplikace uživatele odhlásí
}

// Záznam o PINu, který se ukládá do Keychain. Samotný PIN v něm není,
// jen jeho hash. Z hashe PIN zpátky spočítat nejde, jde jen ověřit, jestli
// nově zadaný PIN dá stejný hash.
//
// Sůl je náhodných 16 bajtů, které se přidají k PINu před výpočtem hashe.
// Díky ní mají dva telefony se stejným PINem (např. 123456) úplně jiný hash.
//
// Codable: záznam se dá převést na data (JSON) a uložit do Keychain jako celek.
struct PINRecord: Codable, Equatable {
    static let length = 6        // PIN má šest číslic
    static let maxAttempts = 5   // po pátém špatném pokusu se uživatel odhlásí

    let salt: Data
    let hash: Data
    // Kolik špatných pokusů je za sebou. Ukládá se s PINem, aby se počítadlo
    // nevynulovalo, když někdo aplikaci zavře a znovu otevře.
    private(set) var failedAttempts = 0

    // Nový záznam z PINu, který si uživatel právě zvolil.
    init(pin: String) {
        // UInt8.random používá systémový generátor náhodných čísel vhodný pro šifrování.
        let salt = Data((0..<16).map { _ in UInt8.random(in: 0...255) })
        self.salt = salt
        self.hash = Self.hash(pin: pin, salt: salt)
    }

    // Zkontroluje zadaný PIN a podle výsledku upraví počítadlo špatných pokusů.
    // mutating: funkce mění samotný záznam, proto se pak musí znovu uložit.
    mutating func check(_ pin: String) -> PINCheckResult {
        if failedAttempts >= Self.maxAttempts {
            return .tooManyAttempts
        }
        if Self.hash(pin: pin, salt: salt) == hash {
            failedAttempts = 0
            return .correct
        }
        failedAttempts += 1
        if failedAttempts >= Self.maxAttempts {
            return .tooManyAttempts
        }
        return .wrong(remainingAttempts: Self.maxAttempts - failedAttempts)
    }

    // Úspěšné odemknutí jinak (Face ID) počítadlo špatných pokusů vynuluje.
    mutating func resetFailedAttempts() {
        failedAttempts = 0
    }

    // SHA-256 ze soli a PINu. Výsledek má vždy 32 bajtů.
    private static func hash(pin: String, salt: Data) -> Data {
        Data(SHA256.hash(data: salt + Data(pin.utf8)))
    }
}
