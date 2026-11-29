import Foundation
import Security

// Keychain je systémový trezor iOS na citlivé údaje (hesla, klíče). Data jsou zašifrovaná
// a přečíst je smí jen tahle aplikace. Tady se do něj ukládá PIN (jen jako hash),
// později i klíč k Trading 212.
//
// Keychain má starší rozhraní v jazyce C: dotaz se skládá jako slovník [klíč: hodnota]
// a funkce SecItem… vrací stavový kód (errSecSuccess = povedlo se).
//
//     try Keychain.save(data, for: "pin")
//     let data = Keychain.load("pin")
//     Keychain.delete("pin")
enum Keychain {
    struct SaveError: Error {
        let status: OSStatus
    }

    // Základ dotazu: obecné „heslo“ aplikace pojmenované klíčem (např. "pin").
    private static func query(for key: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Bundle.main.bundleIdentifier ?? "app",
            kSecAttrAccount as String: key,
        ]
    }

    // Uloží data pod klíčem. Starou hodnotu nejdřív smaže, aby nevznikl duplicitní záznam.
    static func save(_ data: Data, for key: String) throws {
        delete(key)
        var attributes = query(for: key)
        attributes[kSecValueData as String] = data
        // Čitelné jen v odemčeném telefonu a nepřenese se do zálohy na jiný telefon.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else {
            throw SaveError(status: status)
        }
    }

    // Načte data pod klíčem, nebo nil, když tam nic není.
    static func load(_ key: String) -> Data? {
        var request = query(for: key)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    // Smaže data pod klíčem. Když tam nic není, nic se nestane.
    static func delete(_ key: String) {
        SecItemDelete(query(for: key) as CFDictionary)
    }
}
