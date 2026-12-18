import Foundation
import Security

/// A tiny wrapper for storing secrets (like the Telegram bot token) in the Keychain instead
/// of UserDefaults, where any backup or file dump would show them in plain text.
struct Keychain {
    let service: String

    func read(_ account: String) -> String? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Saving an empty value deletes the item.
    @discardableResult
    func write(_ value: String, for account: String) -> Bool {
        SecItemDelete(baseQuery(account) as CFDictionary)
        guard !value.isEmpty else { return true }
        var query = baseQuery(account)
        query[kSecValueData as String] = Data(value.utf8)
        // Readable while the phone is locked (alerts go out overnight), never synced off it.
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil) == errSecSuccess
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }
}
