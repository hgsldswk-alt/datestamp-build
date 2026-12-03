import Foundation
import Security

enum TasteVault {
    private static let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "com.hgsldswk.datestamp",
        kSecAttrAccount as String: "used-premium-styles"
    ]

    static func read() -> Set<StampStyle> {
        var query = key
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return [] }
        return (try? JSONDecoder().decode(Set<StampStyle>.self, from: data)) ?? []
    }

    static func save(_ styles: Set<StampStyle>) {
        guard let data = try? JSONEncoder().encode(styles) else { return }
        let attributes = [kSecValueData as String: data]
        if SecItemUpdate(key as CFDictionary, attributes as CFDictionary) == errSecItemNotFound {
            var item = key
            item[kSecValueData as String] = data
            item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(item as CFDictionary, nil)
        }
    }
}
