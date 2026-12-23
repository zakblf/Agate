import Foundation

// A base's settings and the vault's, written on the write queue like the
// notes. Two kinds of change share `base.json`: the settings (views,
// fields, templates), changed from Options, and the values of the base's
// PDFs and images, set from a view. Each writer used to put back the whole
// file as it had last read it, so one could take away what the other had
// just written, and two quick changes could reach the disk out of order.
extension VaultSession {
    /// Changes a base's settings as they are on disk now: read on the
    /// write queue, after every write asked before, `change` applied,
    /// written back. Returns the settings written, for the app to show.
    /// A locked base's settings are sealed with `lock`.
    public nonisolated static func updateBaseSettings(
        at base: URL, store: VaultStore, lock: (key: VaultKey, name: String)? = nil,
        _ change: @escaping @Sendable (inout BaseConfig) -> Void
    ) async throws -> BaseConfig {
        try await queuedWrite { try changeBaseSettings(at: base, store: store, lock: lock, change) }
    }

    /// The same, waiting for it: for the Mac, whose menus and drags show
    /// the change in the same frame.
    public nonisolated static func updateBaseSettingsNow(
        at base: URL, store: VaultStore, lock: (key: VaultKey, name: String)? = nil, _ change: (inout BaseConfig) -> Void
    ) throws -> BaseConfig {
        try writer.sync { try changeBaseSettings(at: base, store: store, lock: lock, change) }
    }

    /// Changes `vault.json` as it is on disk now, on the write queue.
    /// Returns what was written.
    public nonisolated static func updateVaultSettings(
        store: VaultStore, _ change: @escaping @Sendable (inout VaultConfig) -> Void
    ) async throws -> VaultConfig {
        try await queuedWrite { try changeVaultSettings(store: store, change) }
    }

    /// The same, waiting for it, for the Mac.
    public nonisolated static func updateVaultSettingsNow(
        store: VaultStore, _ change: (inout VaultConfig) -> Void
    ) throws -> VaultConfig {
        try writer.sync { try changeVaultSettings(store: store, change) }
    }

    private nonisolated static func changeVaultSettings(
        store: VaultStore, _ change: (inout VaultConfig) -> Void
    ) throws -> VaultConfig {
        var config = try store.vaultConfig()
        change(&config)
        try store.saveVaultConfig(config)
        return config
    }

    private nonisolated static func changeBaseSettings(
        at base: URL, store: VaultStore, lock: (key: VaultKey, name: String)?, _ change: (inout BaseConfig) -> Void
    ) throws -> BaseConfig {
        if let lock {
            let locker = Locker(store: store, key: lock.key)
            var config = try locker.header(ofLockedBase: base).config
            change(&config)
            try locker.saveHeader(name: lock.name, config: config, ofLockedBase: base)
            return config
        }
        var config = try storedSettings(at: base, store: store)
        change(&config)
        try store.saveBaseConfig(config, at: base)
        return config
    }

    /// The settings a change applies to. Settings that are there but can't
    /// be read (not downloaded yet, damaged, or written by a newer Agate)
    /// stop the change: written over from empty ones, the base would lose
    /// its fields, its views and its files' values.
    private nonisolated static func storedSettings(at base: URL, store: VaultStore) throws -> BaseConfig {
        let file = base.appendingPathComponent(VaultLayout.baseConfigFile)
        let placeholder = base.appendingPathComponent("." + VaultLayout.baseConfigFile + ".icloud")
        guard FileIO.exists(file) || FileIO.exists(placeholder) else { return BaseConfig() }
        do {
            return try store.baseConfig(at: base)
        } catch {
            throw VaultError.unreadableSettings(base.lastPathComponent)
        }
    }
}
