import LocalAuthentication
import SwiftUI
import VaultKit

/// Face ID, Touch ID or the device passcode, before the vault key is read
/// from the keychain or the app is shown.
enum Biometrics {
    /// True once the owner of the device is confirmed. A device without a
    /// passcode has nothing to check against, so it passes.
    static func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            return error?.code == LAError.Code.passcodeNotSet.rawValue
        }
        do {
            return try await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)
        } catch {
            return false
        }
    }

    /// "Face ID", "Touch ID", "Optic ID" or "Passcode", for labels.
    static var methodName: String {
        let context = LAContext()
        var error: NSError?
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: &error)
        switch context.biometryType {
        case .faceID: return String(localized: "Face ID")
        case .touchID: return String(localized: "Touch ID")
        case .opticID: return String(localized: "Optic ID")
        case .none: return String(localized: "Passcode")
        @unknown default: return String(localized: "Passcode")
        }
    }
}

/// Shown over everything while "Require Face ID" is on and the app has
/// not been unlocked since it came back.
struct AppLockScreen: View {
    @Environment(MobileModel.self) private var model

    var body: some View {
        EmptyState(systemImage: "lock", message: String(localized: "Agate is locked."), actionTitle: String(localized: "Unlock with \(Biometrics.methodName)")) {
            Task { await model.authenticateApp() }
        }
        .background(Theme.page)
    }
}

/// What a locked base, or a sealed note or file, shows until it is
/// unlocked: a small padlock, one line and Unlock, as on the Mac.
struct LockedPlaceholder: View {
    @Environment(MobileModel.self) private var model
    /// The line, naming what is locked: "This note is locked.", or the
    /// base's or note's name.
    let message: String
    let unlock: () async -> Void
    @State private var hasKey = true

    var body: some View {
        Group {
            if !model.vaultConfig.isEncryptionSetUp {
                EmptyState(systemImage: "lock", message: String(localized: "Encryption is not set up on this vault."))
            } else if hasKey {
                EmptyState(systemImage: "lock", message: message, actionTitle: String(localized: "Unlock")) {
                    Task { await unlock() }
                }
            } else {
                EmptyState(systemImage: "lock", message: String(localized: "This iPhone needs the recovery key once."),
                           actionTitle: String(localized: "Enter Recovery Key")) {
                    model.showsRecoveryEntry = true
                }
            }
        }
        .task { hasKey = model.hasKeyOnDevice() }
        .onChange(of: model.showsRecoveryEntry) { _, shows in
            if !shows { hasKey = model.hasKeyOnDevice() }
        }
    }
}

/// The 24 recovery words in two numbered columns.
struct RecoveryWordsGrid: View {
    let words: [String]

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
            ForEach(Array(words.enumerated()), id: \.offset) { position, word in
                HStack(spacing: 8) {
                    Text("\(position + 1)")
                        .font(.caption.weight(.medium).monospacedDigit())
                        .foregroundStyle(Theme.tertiaryText)
                        .frame(minWidth: 20, alignment: .trailing)
                    Text(word)
                        .font(.system(.subheadline, design: .monospaced).weight(.medium))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 36)
                .cardBackground(Theme.smallRadius)
            }
        }
    }
}
