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

    // Uloží data pod klíčem, nebo přepíše stará. Stará hodnota se předem nemaže:
    // kdyby se uložení nové nepovedlo, nezbylo by nic.
    static func save(_ data: Data, for key: String) throws {
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            // Čitelné jen v odemčeném telefonu a nepřenese se do zálohy na jiný telefon.
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
        ]
        var status = SecItemUpdate(query(for: key) as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            // Pod klíčem ještě nic není – přidá se nový záznam (dotaz + údaje dohromady).
            let newItem = query(for: key).merging(attributes) { _, new in new }
            status = SecItemAdd(newItem as CFDictionary, nil)
        }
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

    // Není pod klíčem opravdu nic? Když data jsou, ale telefon je zamčený a přečíst je teď
    // nejde, vrátí false (load by v obou případech vrátil nil).
    static func isEmpty(_ key: String) -> Bool {
        SecItemCopyMatching(query(for: key) as CFDictionary, nil) == errSecItemNotFound
    }

    // Smaže data pod klíčem. Když tam nic není, nic se nestane.
    static func delete(_ key: String) {
        SecItemDelete(query(for: key) as CFDictionary)
    }
}
