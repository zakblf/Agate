import CryptoKit
import Foundation
import LocalAuthentication
import Security

public enum LockError: LocalizedError, Equatable {
    case wrongKey
    case damaged(String)
    case notSetUp
    case alreadySetUp
    case invalidRecoveryWord(String)
    case invalidRecoveryKey
    case keychain(Int32)
    case imageInLockedItem
    case locked
    case leftInClear([String])
    case baseLeftInClear(String)
    case sharedInClear([String])
    case earlyLock
    case changedMeanwhile(String)

    public var errorDescription: String? {
        switch self {
        case .wrongKey: L10n.string("This key does not open this vault.")
        case .damaged(let name): L10n.string("“\(name)” could not be decrypted. The file may be damaged.")
        case .notSetUp: L10n.string("Encryption is not set up for this vault yet.")
        case .alreadySetUp: L10n.string("Encryption is already set up for this vault, maybe on another device. Enter its recovery key.")
        case .invalidRecoveryWord(let word): L10n.string("“\(word)” is not one of the recovery key words.")
        case .invalidRecoveryKey: L10n.string("This recovery key is not valid. Check the order of the 24 words.")
        case .keychain(let status): L10n.string("The keychain refused the vault key (error \(status)).")
        case .imageInLockedItem: L10n.string("Images can’t be added to an encrypted note: they would be saved in clear.")
        case .locked: L10n.string("This note is locked. Unlock it to change its text.")
        case .earlyLock:
            L10n.string("This was locked by an early build of Agate, which this version no longer opens. Choose Remove Lock to put it back in clear, then lock it again.")
        case .changedMeanwhile(let name):
            L10n.string("Another app or device changed “\(name)” at the same moment, so nothing was done. Try again.")
        case .sharedInClear(let paths):
            L10n.string("The note is locked, but these images stay readable, since other notes show them too: \(paths.joined(separator: ", ")). To hide them, keep each image in one locked note only.")
        case .baseLeftInClear(let path):
            L10n.string("The base is locked, but its copy in clear could not be deleted yet: \(path). Agate deletes it the next time this vault opens.")
        case .leftInClear(let paths):
            L10n.string("The note is locked, but these files could not be removed and are still readable: \(paths.joined(separator: ", ")). Delete them in the Finder or Files.")
        }
    }
}

/// A 256-bit key, sealing with AES-256-GCM: the vault's, which seals the
/// key of each locked note, file and base, or one of those.
public struct VaultKey: Sendable, Equatable {
    /// The 32 bytes of the key.
    public let data: Data

    /// A new random key.
    public init() {
        data = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }

    public init(data: Data) throws {
        guard data.count == 32 else { throw LockError.invalidRecoveryKey }
        self.data = data
    }

    private var key: SymmetricKey { SymmetricKey(data: data) }

    /// The key written back from its 24 recovery words.
    public init(recoveryWords: [String]) throws {
        try self.init(data: RecoveryKey.data(from: recoveryWords))
    }

    /// The key as 24 words, shown once so the user can write it down.
    public var recoveryWords: [String] {
        RecoveryKey.words(for: data)
    }

    /// Every sealed file starts with these bytes, then the AES-GCM nonce,
    /// ciphertext and tag.
    static let magic = Data("GYRLOCK1".utf8)

    func seal(_ plaintext: Data) throws -> Data {
        let box = try AES.GCM.seal(plaintext, using: key)
        guard let combined = box.combined else { throw LockError.damaged("") }
        return Self.magic + combined
    }

    func unseal(_ sealed: Data, name: String = "") throws -> Data {
        guard sealed.count > Self.magic.count, sealed.prefix(Self.magic.count) == Self.magic else {
            throw LockError.damaged(name)
        }
        // Too short to hold a nonce and a tag: cut off, not the wrong key.
        guard let box = try? AES.GCM.SealedBox(combined: sealed.dropFirst(Self.magic.count)) else {
            throw LockError.damaged(name)
        }
        do {
            return try AES.GCM.open(box, using: key)
        } catch {
            // AES-GCM can't tell a wrong key from a changed file.
            throw LockError.wrongKey
        }
    }

    private static let checkText = Data("agate-vault-key-check".utf8)

    /// A sealed known text, kept in `vault.json` to tell whether a key is
    /// the vault's own without trying it on a note.
    func makeCheck() throws -> String {
        try seal(Self.checkText).base64EncodedString()
    }

    /// Whether this key is the one the check was sealed with. AES-GCM
    /// opens a sealed text only with its own key, so opening it is the
    /// proof, whatever text it holds.
    func matches(check: String) -> Bool {
        guard let data = Data(base64Encoded: check) else { return false }
        return (try? unseal(data)) != nil
    }
}

/// Writes 32 bytes as 24 words and back, the same way as BIP-39: 256 bits
/// plus an 8-bit checksum, cut into 24 groups of 11 bits.
public enum RecoveryKey {
    public static func words(for data: Data) -> [String] {
        let checksum = Array(SHA256.hash(data: data))[0]
        var bits: [Bool] = []
        for byte in data + [checksum] {
            for shift in (0..<8).reversed() {
                bits.append((byte >> shift) & 1 == 1)
            }
        }
        return stride(from: 0, to: 264, by: 11).map { start in
            let index = bits[start..<start + 11].reduce(Int(0)) { ($0 << 1) | ($1 ? 1 : 0) }
            return RecoveryWordList.words[index]
        }
    }

    /// Accepts the words in any case, separated by spaces, commas or lines.
    public static func data(from words: [String]) throws -> Data {
        let clean = words
            .flatMap { $0.split(whereSeparator: { $0.isWhitespace || $0 == "," }) }
            .map { $0.lowercased() }
        guard clean.count == 24 else { throw LockError.invalidRecoveryKey }
        var bits: [Bool] = []
        for word in clean {
            guard let index = wordIndex[word] else { throw LockError.invalidRecoveryWord(word) }
            for shift in (0..<11).reversed() {
                bits.append((index >> shift) & 1 == 1)
            }
        }
        var bytes: [UInt8] = []
        for start in stride(from: 0, to: 264, by: 8) {
            bytes.append(bits[start..<start + 8].reduce(UInt8(0)) { ($0 << 1) | ($1 ? 1 : 0) })
        }
        let data = Data(bytes.prefix(32))
        guard Array(SHA256.hash(data: data))[0] == bytes[32] else { throw LockError.invalidRecoveryKey }
        return data
    }

    public static func parse(_ text: String) throws -> Data {
        try data(from: [text])
    }

    private static let wordIndex: [String: Int] = {
        var map: [String: Int] = [:]
        for (index, word) in RecoveryWordList.words.enumerated() { map[word] = index }
        return map
    }()
}

/// Keeps each vault's key in this device's keychain, under the vault's id.
///
/// The item never leaves this device, and the system itself asks for Touch
/// ID, Face ID or the device password before it hands the key over, so code
/// running inside the app cannot read it without the owner. On a Mac this
/// needs an app signed with a developer team: an ad hoc build keeps the key
/// in the login keychain, behind the app's own check, as before.
public enum VaultKeychain {
    /// Keys kept the old way, with no check of their own.
    static let service = "com.zakblf.agate.vault-key"
    /// Keys behind the system's check: a name of their own, since on an
    /// iPhone both live in the same keychain.
    static let protectedService = "com.zakblf.agate.vault-key.owner"

    /// Stores the key. False when this device cannot protect it, an iPhone
    /// without a passcode: the recovery words are then the way in.
    @discardableResult
    public static func save(_ key: VaultKey, vaultID: String) throws -> Bool {
        guard hasPasscode else {
            delete(vaultID: vaultID)
            return false
        }
        // A key kept the old way stays until the new one is in: a refused
        // save then leaves the device with the key it had.
        SecItemDelete(protectedItem(vaultID) as CFDictionary)
        let status = saveProtected(key, vaultID: vaultID)
        #if os(macOS)
        if status == errSecMissingEntitlement {
            SecItemDelete(item(vaultID) as CFDictionary)
            var query = item(vaultID)
            query[kSecAttrLabel as String] = "Agate vault key"
            query[kSecValueData as String] = key.data
            let status = SecItemAdd(query as CFDictionary, nil)
            guard status == errSecSuccess else { throw LockError.keychain(status) }
            return true
        }
        #endif
        guard status == errSecSuccess else { throw LockError.keychain(status) }
        SecItemDelete(item(vaultID) as CFDictionary)
        return true
    }

    /// The key, once the system has confirmed the owner with `reason`. Nil
    /// when this device does not hold it; `CancellationError` when the owner
    /// cancels. Waits for their answer, so it is called off the main thread.
    public static func load(vaultID: String, reason: String) throws -> VaultKey? {
        let context = LAContext()
        context.localizedReason = reason
        var query = protectedItem(vaultID)
        query[kSecUseAuthenticationContext as String] = context
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        switch status {
        case errSecSuccess:
            guard let data = result as? Data else { throw LockError.keychain(status) }
            return try VaultKey(data: data)
        case errSecUserCanceled, errSecAuthFailed:
            throw CancellationError()
        case errSecItemNotFound, errSecMissingEntitlement:
            return try loadUnprotected(vaultID: vaultID, context: context)
        default:
            throw LockError.keychain(status)
        }
    }

    /// Whether this device holds the key, without asking for the owner.
    public static func contains(vaultID: String) -> Bool {
        let context = LAContext()
        context.interactionNotAllowed = true
        for entry in [protectedItem(vaultID), item(vaultID)] {
            var query = entry
            query[kSecUseAuthenticationContext as String] = context
            query[kSecReturnAttributes as String] = true
            let status = SecItemCopyMatching(query as CFDictionary, nil)
            if status == errSecSuccess || status == errSecInteractionNotAllowed { return true }
        }
        return false
    }

    public static func delete(vaultID: String) {
        SecItemDelete(protectedItem(vaultID) as CFDictionary)
        SecItemDelete(item(vaultID) as CFDictionary)
    }

    private static func item(_ vaultID: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: vaultID,
        ]
    }

    private static func protectedItem(_ vaultID: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: protectedService,
            kSecAttrAccount as String: vaultID,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    /// Readable only after the owner is confirmed, only while the device
    /// has a passcode, and only on this device.
    private static func saveProtected(_ key: VaultKey, vaultID: String) -> OSStatus {
        guard let access = SecAccessControlCreateWithFlags(
            nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .userPresence, nil)
        else { return errSecParam }
        var query = protectedItem(vaultID)
        query[kSecAttrAccessControl as String] = access
        query[kSecAttrLabel as String] = "Agate vault key"
        query[kSecValueData as String] = key.data
        return SecItemAdd(query as CFDictionary, nil)
    }

    /// A key kept the old way, with no check of its own: the app confirms
    /// the owner, then moves the key under the system's check when it can.
    private static func loadUnprotected(vaultID: String, context: LAContext) throws -> VaultKey? {
        var query = item(vaultID)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw LockError.keychain(status) }
        guard ownerConfirmed(with: context) else { throw CancellationError() }
        let key = try VaultKey(data: data)
        if hasPasscode, saveProtected(key, vaultID: vaultID) == errSecSuccess {
            SecItemDelete(item(vaultID) as CFDictionary)
        }
        return key
    }

    /// Whether the device has a passcode or password to confirm the owner.
    private static var hasPasscode: Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) || !DeviceOwner.hasNoPasscode(error)
    }

    private static func ownerConfirmed(with context: LAContext) -> Bool {
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return DeviceOwner.hasNoPasscode(error)
        }
        final class Answer: @unchecked Sendable { var confirmed = false }
        let answer = Answer()
        let done = DispatchSemaphore(value: 0)
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: context.localizedReason) { success, _ in
            answer.confirmed = success
            done.signal()
        }
        done.wait()
        return answer.confirmed
    }
}

/// The owner of the Mac or iPhone, confirmed by Touch ID, Face ID, Apple
/// Watch, or the password or passcode.
public enum DeviceOwner {
    /// True once the owner is confirmed. A device without a password or
    /// passcode has nothing to check against, so it passes; any other
    /// reason for not asking doesn't.
    public static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return hasNoPasscode(error) }
        return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    static func hasNoPasscode(_ error: NSError?) -> Bool {
        error?.code == LAError.Code.passcodeNotSet.rawValue
    }
}
