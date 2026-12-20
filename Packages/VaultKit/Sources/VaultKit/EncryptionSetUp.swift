import Foundation

/// Where a vault's key is kept on this device: the keychain in the apps
/// (`VaultKeychain`), another store in tests.
public protocol VaultKeyStore: Sendable {
    /// Keeps the key. False when this device cannot protect it.
    @discardableResult
    func save(_ key: VaultKey, vaultID: String) throws -> Bool
}

/// The device's keychain.
public struct SystemKeychain: VaultKeyStore {
    public init() {}

    public func save(_ key: VaultKey, vaultID: String) throws -> Bool {
        try VaultKeychain.save(key, vaultID: vaultID)
    }
}

/// Encryption turned on for a vault: its new key, whatever happened when
/// it was kept on this device.
public struct EncryptionSetUp: Sendable {
    public let key: VaultKey
    /// The vault's settings, with its id and key check.
    public let config: VaultConfig?
    /// Why the key could not be kept on this device, if it could not: its
    /// recovery words must be shown anyway, they are then the only way in.
    public let keepingError: (any Error)?

    public var recoveryWords: [String] { key.recoveryWords }
}

extension Locker {
    /// Turns encryption on and keeps the key in `keys`. Throws only when
    /// it was not turned on (`LockError.alreadySetUp` when another device
    /// did it first). Once it is, the vault checks keys against this one,
    /// so the caller shows its recovery words whatever else failed.
    public static func turnOnEncryption(in store: VaultStore, keepingKeyIn keys: some VaultKeyStore = SystemKeychain()) throws -> EncryptionSetUp {
        let key = try setUp(in: store)
        do {
            let config = try store.vaultConfig()
            guard let id = config.id else { throw LockError.notSetUp }
            try keys.save(key, vaultID: id)
            return EncryptionSetUp(key: key, config: config, keepingError: nil)
        } catch {
            return EncryptionSetUp(key: key, config: try? store.vaultConfig(), keepingError: error)
        }
    }
}
