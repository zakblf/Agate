import Foundation

/// Joins two versions of a base's settings or of `vault.json` that iCloud
/// kept as a conflict: each device changed the file without the other's
/// change. A copy set aside next to the file was never read again, so the
/// other device's views, fields, values and favorites were lost. Here the
/// current version keeps what both have, and what only the other has is
/// added: nothing is lost, though something deleted on one device can
/// come back.
public enum SettingsMerge {
    public static func merge(_ current: BaseConfig, with other: BaseConfig) -> BaseConfig {
        var merged = current
        merged.fields += other.fields.filter { field in !current.fields.contains { $0.id == field.id } }
        merged.views += other.views.filter { view in !current.views.contains { $0.id == view.id } }
        merged.templates += other.templates.filter { template in !current.templates.contains { $0.id == template.id } }
        for (name, meta) in other.files where merged.files[name] == nil {
            merged.files[name] = meta
        }
        merged.icon = current.icon ?? other.icon
        merged.encrypted = current.encrypted || other.encrypted
        merged.banner = current.banner ?? other.banner
        merged.bannerFills = current.bannerFills || other.bannerFills
        merged.notePanelWidth = current.notePanelWidth ?? other.notePanelWidth
        merged.viewTabs = current.viewTabs ?? other.viewTabs
        merged.color = current.color ?? other.color
        merged.unknownKeys.add(other.unknownKeys)
        return merged
    }

    public static func merge(_ current: VaultConfig, with other: VaultConfig) -> VaultConfig {
        var merged = current
        merged.favorites += other.favorites.filter { !current.favorites.contains($0) }
        merged.icon = current.icon ?? other.icon
        merged.tagColors.merge(other.tagColors) { mine, _ in mine }
        for category in other.categories {
            if let index = merged.categories.firstIndex(where: { $0.name == category.name }) {
                merged.categories[index].bases += category.bases.filter { !merged.categories[index].bases.contains($0) }
            } else {
                merged.categories.append(category)
            }
        }
        // A base filed in a category on one device is not also loose.
        let filed = Set(merged.categories.flatMap(\.bases))
        merged.baseOrder += other.baseOrder.filter { !current.baseOrder.contains($0) && !filed.contains($0) }
        // The check goes with the id its key is kept under: never one from
        // each side.
        let encrypted = current.keyCheck == nil && other.keyCheck != nil ? other : current
        merged.id = encrypted.id ?? current.id ?? other.id
        merged.keyCheck = encrypted.keyCheck
        merged.unknownKeys.add(other.unknownKeys)
        return merged
    }

    /// The two versions of `base.json` or `vault.json` joined, encoded;
    /// nil for another file, or one either version of which can't be read.
    static func merged(_ current: Data, _ other: Data, fileName: String) -> Data? {
        switch fileName {
        case VaultLayout.baseConfigFile:
            guard let a = try? JSONCoding.decode(BaseConfig.self, from: current),
                  let b = try? JSONCoding.decode(BaseConfig.self, from: other) else { return nil }
            return try? JSONCoding.encode(merge(a, with: b))
        case VaultLayout.vaultConfigFile:
            guard let a = try? JSONCoding.decode(VaultConfig.self, from: current),
                  let b = try? JSONCoding.decode(VaultConfig.self, from: other) else { return nil }
            return try? JSONCoding.encode(merge(a, with: b))
        default:
            return nil
        }
    }
}
