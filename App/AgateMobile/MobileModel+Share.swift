import Foundation
import UserNotifications
import VaultKit

// What the app does for "Agate" in Share, which runs apart from it: the
// base last opened, which the sheet can propose, and the note it saved
// and asked Agate to open.
extension MobileModel {
    /// Remembers the base just opened, for the next note made from Home and
    /// for Settings › Save to Agate › Last Opened in Agate.
    func rememberOpenedBase(_ node: SidebarNode) {
        guard let store, let currentVaultID else { return }
        let place = SharePlace(vault: currentVaultID, base: WebSaveImporter.path(ofBase: node.url, in: store))
        guard place != lastOpened else { return }
        lastOpened = place
        ShareSettings.lastOpened = place
    }

    /// Opens the note the sheet saved, if it was saved in the last ten
    /// minutes: its notification was touched, or Agate came up soon
    /// after. Its vault opens first when another is open.
    func openSharedNote() async {
        guard let pending = ShareSettings.pendingNote else { return }
        ShareSettings.pendingNote = nil
        guard Date().timeIntervalSince(pending.date) < 10 * 60 else { return }
        if pending.vault != currentVaultID {
            guard let vault = vaults.first(where: { $0.id == pending.vault }) else { return }
            await openVault(vault)
            guard currentVaultID == pending.vault else { return }
        }
        openRequest = pending.path
    }

    /// Asks once to send notifications, for the one that opens a note
    /// saved from Share. False when they are refused.
    func allowShareNotifications() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral: return true
        case .denied: return false
        default: return (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        }
    }
}
