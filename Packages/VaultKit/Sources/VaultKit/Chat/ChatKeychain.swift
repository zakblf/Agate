import Foundation
import Security

/// The keys the person gives Agate's chat, one for each provider, in this
/// device's keychain: never in the vault, nor in the app's settings.
public enum ChatKeychain {
    static let service = "com.zakblf.agate.ai-key"

    public static func key(for providerID: String) -> String? {
        for var query in [item(providerID, protected: true), item(providerID, protected: false)] {
            query[kSecReturnData as String] = true
            query[kSecMatchLimit as String] = kSecMatchLimitOne
            var result: AnyObject?
            if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data {
                return String(decoding: data, as: UTF8.self)
            }
        }
        return nil
    }

    /// Keeps `key`, or forgets the provider's key when it is nil or empty.
    public static func setKey(_ key: String?, for providerID: String) throws {
        delete(providerID)
        guard let key = key?.trimmingCharacters(in: .whitespacesAndNewlines), !key.isEmpty else { return }
        var status = add(key, item(providerID, protected: true))
        #if os(macOS)
        // An app signed without a team has no data protection keychain:
        // the login keychain then.
        if status == errSecMissingEntitlement { status = add(key, item(providerID, protected: false)) }
        #endif
        guard status == errSecSuccess else { throw LockError.keychain(status) }
    }

    public static func hasKey(for providerID: String) -> Bool {
        key(for: providerID) != nil
    }

    private static func delete(_ providerID: String) {
        SecItemDelete(item(providerID, protected: true) as CFDictionary)
        SecItemDelete(item(providerID, protected: false) as CFDictionary)
    }

    private static func add(_ key: String, _ item: [String: Any]) -> OSStatus {
        var query = item
        query[kSecAttrLabel as String] = "Agate AI key"
        query[kSecValueData as String] = Data(key.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(query as CFDictionary, nil)
    }

    private static func item(_ providerID: String, protected: Bool) -> [String: Any] {
        var item: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: providerID,
        ]
        if protected { item[kSecUseDataProtectionKeychain as String] = true }
        return item
    }
}
