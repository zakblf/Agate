import Foundation
import Testing
@testable import VaultKit

/// Audit S2: an iCloud conflict on the settings joins both versions.
@Suite struct SettingsMergeTests {
    @Test func aBasesTwoVersionsKeepBothDevicesChanges() throws {
        var mac = BaseConfig(fields: [FieldDefinition(id: "status", name: "Status", type: .select)])
        mac.color = "blue"
        mac.files["Lease.pdf"] = FileMeta(tags: ["housing"])
        var iphone = BaseConfig(fields: [
            FieldDefinition(id: "status", name: "State", type: .select),
            FieldDefinition(id: "due", name: "Due", type: .date),
        ])
        iphone.views.append(ViewConfig(id: "board", name: "Board", type: .cards, groupBy: "status"))
        iphone.files["Scan.png"] = FileMeta(tags: ["receipt"])
        iphone.files["Lease.pdf"] = FileMeta(tags: ["old"])

        let merged = SettingsMerge.merge(mac, with: iphone)
        #expect(merged.fields.map(\.id) == ["status", "due"])
        #expect(merged.fields[0].name == "Status")
        #expect(merged.views.contains { $0.id == "board" })
        #expect(merged.files["Scan.png"]?.tags == ["receipt"])
        #expect(merged.files["Lease.pdf"]?.tags == ["housing"])
        #expect(merged.color == "blue")
    }

    @Test func theVaultsTwoVersionsKeepBothDevicesChanges() throws {
        var mac = VaultConfig(tagColors: ["work": "blue"], favorites: ["Reads"], categories: [VaultCategory(name: "Home", bases: ["Reads"])])
        mac.id = "vault"
        mac.keyCheck = "check"
        let iphone = VaultConfig(
            tagColors: ["work": "red", "home": "green"], favorites: ["Reads", "Trips"],
            categories: [VaultCategory(name: "Home", bases: ["Recipes"]), VaultCategory(name: "Work", bases: ["Projects"])],
            baseOrder: ["Inbox", "Projects"])
        let merged = SettingsMerge.merge(mac, with: iphone)
        #expect(merged.favorites == ["Reads", "Trips"])
        #expect(merged.tagColors == ["work": "blue", "home": "green"])
        #expect(merged.categories.map(\.name) == ["Home", "Work"])
        #expect(merged.categories[0].bases == ["Reads", "Recipes"])
        #expect(merged.baseOrder == ["Inbox"])
        #expect(merged.id == "vault" && merged.keyCheck == "check")
        #expect(merged.icon == nil)
        #expect(SettingsMerge.merge(mac, with: VaultConfig(icon: "📚")).icon == "📚")
        #expect(SettingsMerge.merge(VaultConfig(icon: "book"), with: VaultConfig(icon: "📚")).icon == "book")
    }

    @Test func theKeysCheckKeepsItsVaultsID() {
        var mac = VaultConfig()
        mac.id = "mac"
        var iphone = VaultConfig()
        iphone.id = "iphone"
        iphone.keyCheck = "check"
        for merged in [SettingsMerge.merge(mac, with: iphone), SettingsMerge.merge(iphone, with: mac)] {
            #expect(merged.id == "iphone" && merged.keyCheck == "check")
        }
    }

    @Test func otherFilesAndUnreadableSettingsAreNotMerged() throws {
        let config = try JSONCoding.encode(BaseConfig())
        #expect(SettingsMerge.merged(config, config, fileName: "Dune.md") == nil)
        #expect(SettingsMerge.merged(config, Data("not json".utf8), fileName: VaultLayout.baseConfigFile) == nil)
        #expect(SettingsMerge.merged(config, config, fileName: VaultLayout.baseConfigFile) != nil)
    }
}
