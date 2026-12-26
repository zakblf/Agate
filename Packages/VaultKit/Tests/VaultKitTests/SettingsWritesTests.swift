import Foundation
import Testing
@testable import VaultKit

@Suite struct SettingsWritesTests {
    /// Audit D7: what the Mac changes keeps a PDF's tag, and what another
    /// device wrote since the settings were read.
    @Test func aChangeOnTheMacKeepsWhatWasWrittenSince() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        try await VaultSession.queuedWrite { try store.updateProperties(at: pdf) { $0.tags = ["housing"] } }
        var fromElsewhere = try store.baseConfig(at: store.inboxURL)
        fromElsewhere.icon = "book"
        try store.saveBaseConfig(fromElsewhere, at: store.inboxURL)
        let returned = try VaultSession.updateBaseSettingsNow(at: store.inboxURL, store: store) { $0.banner = "cover" }
        let written = try store.baseConfig(at: store.inboxURL)
        #expect(written == returned)
        #expect(written.banner == "cover")
        #expect(written.icon == "book")
        #expect(written.files["Lease.pdf"]?.tags == ["housing"])

        try store.saveVaultConfig(VaultConfig(tagColors: ["work": "blue"]))
        let vault = try VaultSession.updateVaultSettingsNow(store: store) { $0.favorites = ["Inbox"] }
        #expect(vault.tagColors["work"] == "blue")
        #expect(try store.vaultConfig() == vault)
    }

    /// Audit D7 and D8 on the iPhone: a change applies to the file as it
    /// is, so neither a tag set meanwhile nor an earlier change is lost.
    @Test func quickChangesKeepEachOtherAndAPDFsTag() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        let base = store.inboxURL
        async let first = VaultSession.updateBaseSettings(at: base, store: store) { $0.banner = "cover" }
        async let tag: Void = VaultSession.queuedWrite { try store.updateProperties(at: pdf) { $0.tags = ["housing"] } }
        async let second = VaultSession.updateBaseSettings(at: base, store: store) { $0.icon = "book" }
        _ = try await (first, tag, second)
        let written = try store.baseConfig(at: base)
        #expect(written.banner == "cover")
        #expect(written.icon == "book")
        #expect(written.files["Lease.pdf"]?.tags == ["housing"])

        async let a = VaultSession.updateVaultSettings(store: store) { $0.favorites.append("Inbox") }
        async let b = VaultSession.updateVaultSettings(store: store) { $0.tagColors["work"] = "blue" }
        _ = try await (a, b)
        let vault = try store.vaultConfig()
        #expect(vault.favorites == ["Inbox"])
        #expect(vault.tagColors["work"] == "blue")
    }

    /// Settings that can't be read are left as they are, not replaced with
    /// empty ones: damaged, or with views of a shape Agate doesn't know. (A
    /// filter of a newer Agate no longer makes them unreadable: its view
    /// shows without it, and it is kept, `UnknownKeysTests`.)
    @Test(arguments: [
        "{ \"fields\": [",
        #"{ "version": 1, "views": "list" }"#,
        #"{ "version": 1, "views": [{ "id": "a", "type": "list" }] }"#,
    ])
    func settingsThatCantBeReadAreNotReplaced(_ text: String) async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let base = store.inboxURL
        let file = base.appendingPathComponent(VaultLayout.baseConfigFile)
        try FileIO.write(text, to: file)
        await #expect(throws: VaultError.unreadableSettings("Inbox")) {
            _ = try await VaultSession.updateBaseSettings(at: base, store: store) { $0.banner = "cover" }
        }
        #expect(throws: VaultError.unreadableSettings("Inbox")) {
            _ = try VaultSession.updateBaseSettingsNow(at: base, store: store) { $0.banner = "cover" }
        }
        #expect(try FileIO.readString(file) == text)
        // Said to be unread, so no one saves empty ones over them.
        let node = try #require(try store.sidebar().first { $0.url.lastPathComponent == "Inbox" })
        #expect(node.kind == .base)
        #expect(node.config == nil)
    }
}
