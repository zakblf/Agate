import Foundation
import Testing
@testable import VaultKit

/// The JSON Schemas of `docs/format/schema` name every key and value the
/// app reads, and nothing else: a key added to the code without the schema,
/// or a value the app doesn't know, breaks the build.
@Suite struct FormatSchemaTests {
    static func schema(_ name: String) throws -> [String: Any] {
        let url = FormatDocsTests.folder.appendingPathComponent("schema").appendingPathComponent(name)
        return try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any] ?? [:]
    }

    /// The keys an object of the schema lists, but `$schema`, which is for
    /// editors and kept as any unknown key.
    static func keys(_ object: [String: Any]?) -> Set<String> {
        Set((object?["properties"] as? [String: Any] ?? [:]).keys).subtracting(["$schema"])
    }

    /// The values the schema allows at `path` under an object's properties.
    static func values(_ object: [String: Any]?, _ key: String) -> Set<String> {
        let property = (object?["properties"] as? [String: Any])?[key] as? [String: Any]
        return Set(property?["enum"] as? [String] ?? [])
    }

    static func raw<T: RawRepresentable & CaseIterable>(_ type: T.Type) -> Set<String> where T.RawValue == String {
        Set(T.allCases.map(\.rawValue))
    }

    @Test func theBaseSchemaNamesWhatTheAppReads() throws {
        let base = try Self.schema("base.schema.json")
        let defs = base["$defs"] as? [String: [String: Any]] ?? [:]
        #expect(Self.keys(base) == BaseConfig.knownKeys)
        #expect(Self.keys(defs["view"]) == ViewConfig.knownKeys)
        #expect(Self.keys(defs["field"]) == FieldDefinition.knownKeys)
        #expect(Self.keys(defs["template"]) == NamedTemplate.knownKeys)
        #expect(Self.keys(defs["sortRule"]) == ["field", "dir"])
        #expect(Self.keys(defs["filterRule"]) == ["field", "op", "value"])

        #expect(Self.values(base, "viewTabs") == Self.raw(ViewTabsStyle.self))
        // Every color a tag has but Lagoon, which no folder is drawn in.
        #expect(Self.values(base, "color") == FormatDocsTests.colors.subtracting(["teal"]).union(["ink"]))
        #expect(Self.values(defs["field"], "type") == Self.raw(FieldType.self))
        #expect(Self.values(defs["view"], "type") == Self.raw(ViewType.self))
        #expect(Self.values(defs["view"], "open") == Self.raw(OpenMode.self))
        #expect(Self.values(defs["view"], "coverFormat") == Self.raw(CoverFormat.self))
        #expect(Self.values(defs["view"], "coverSize") == Self.raw(CoverSize.self))
        #expect(Self.values(defs["view"], "fieldStyle") == Self.raw(FieldStyle.self))
        #expect(Self.values(defs["view"], "rowSize") == Self.raw(RowSize.self))
        #expect(Self.values(defs["sortRule"], "dir") == Self.raw(SortRule.Direction.self))
        #expect(Self.values(defs["filterRule"], "op") == Self.raw(FilterRule.Operator.self))
        #expect(Set(defs["visibility"]?["enum"] as? [String] ?? []) == Self.raw(FieldVisibility.self))
    }

    @Test func theVaultSchemaNamesWhatTheAppReads() throws {
        let vault = try Self.schema("vault.schema.json")
        #expect(Self.keys(vault) == VaultConfig.knownKeys)
        let defs = vault["$defs"] as? [String: [String: Any]] ?? [:]
        #expect(Set(defs["color"]?["enum"] as? [String] ?? []) == FormatDocsTests.colors)
    }

    /// A `$schema` key, for editors, is kept as any key the app doesn't know.
    @Test func aSchemaKeyIsKept() throws {
        let config = try JSONCoding.decode(BaseConfig.self, from: Data(#"{ "$schema": "base.schema.json" }"#.utf8))
        let json = try JSONSerialization.jsonObject(with: JSONCoding.encode(config)) as? [String: Any] ?? [:]
        #expect(json["$schema"] as? String == "base.schema.json")
    }
}
