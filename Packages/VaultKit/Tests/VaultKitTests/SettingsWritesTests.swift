import Foundation
import Testing
@testable import VaultKit

@Suite struct SettingsWritesTests {
    /// Audit D7: the Mac writes settings read before a PDF was tagged.
    @Test func settingsWrittenFromAnOlderCopyKeepAPDFsNewTag() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        var settings = try store.baseConfig(at: store.inboxURL)
        try await VaultSession.queuedWrite { try store.updateProperties(at: pdf) { $0.tags = ["housing"] } }
        settings.color = "blue"
        try VaultSession.saveBaseSettingsNow(settings, at: store.inboxURL, store: store)
        let written = try store.baseConfig(at: store.inboxURL)
        #expect(written.color == "blue")
        #expect(written.files["Lease.pdf"]?.tags == ["housing"])
    }

    /// Audit D7 and D8 on the iPhone: a change applies to the file as it
    /// is, so neither a tag set meanwhile nor an earlier change is lost.
    @Test func quickChangesKeepEachOtherAndAPDFsTag() async throws {
        let folder = try TemporaryFolder()
        let store = try VaultStore.makeTestVault(at: folder.url.appendingPathComponent("V"))
        let pdf = store.inboxURL.appendingPathComponent("Lease.pdf")
        try Data("%PDF-test".utf8).write(to: pdf)
        let base = store.inboxURL
        async let first = VaultSession.updateBaseSettings(at: base, store: store) { $0.color = "red" }
        async let tag: Void = VaultSession.queuedWrite { try store.updateProperties(at: pdf) { $0.tags = ["housing"] } }
        async let second = VaultSession.updateBaseSettings(at: base, store: store) { $0.icon = "book" }
        _ = try await (first, tag, second)
        let written = try store.baseConfig(at: base)
        #expect(written.color == "red")
        #expect(written.icon == "book")
        #expect(written.files["Lease.pdf"]?.tags == ["housing"])

        async let a = VaultSession.updateVaultSettings(store: store) { $0.favorites.append("Inbox") }
        async let b = VaultSession.updateVaultSettings(store: store) { $0.tagColors["work"] = "blue" }
        _ = try await (a, b)
        let vault = try store.vaultConfig()
        #expect(vault.favorites == ["Inbox"])
        #expect(vault.tagColors["work"] == "blue")
    }
}
