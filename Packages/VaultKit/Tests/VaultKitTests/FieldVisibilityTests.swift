import Foundation
import Testing
@testable import VaultKit

@Suite struct FieldVisibilityTests {
    @Test func aFieldWithoutVisibilityIsWrittenAsBefore() throws {
        let field = FieldDefinition(id: "status", name: "Status", type: .select, options: [])
        let json = String(decoding: try JSONEncoder().encode(field), as: UTF8.self)
        #expect(!json.contains("visibility"))
        #expect(try JSONDecoder().decode(FieldDefinition.self, from: Data(json.utf8)).visibility == nil)
    }

    @Test func hiddenIsKeptAndUnknownValuesShow() throws {
        var field = FieldDefinition(id: "rating", name: "Rating", type: .rating, max: 5)
        field.visibility = .never
        let decoded = try JSONDecoder().decode(FieldDefinition.self, from: JSONEncoder().encode(field))
        #expect(decoded.isHidden)
        // "whenFilled" was written by a build that had Hide When Empty.
        let older = #"{"id":"a","name":"A","type":"text","visibility":"whenFilled"}"#
        let shown = try JSONDecoder().decode(FieldDefinition.self, from: Data(older.utf8))
        #expect(shown.visibility == .always)
        #expect(!shown.isHidden)
    }

    @Test func modifiedVisibilityIsKeptInTheBase() throws {
        var config = BaseConfig()
        #expect(!String(decoding: try JSONEncoder().encode(config), as: UTF8.self).contains("modifiedVisibility"))
        config.modifiedVisibility = .never
        let decoded = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded.modifiedVisibility == .never)
    }

    @Test func aNoteShowsItsDatesFirstThenTheFields() {
        let config = BaseConfig(fields: [
            FieldDefinition(id: "a", name: "A", type: .text),
            FieldDefinition(id: "b", name: "B", type: .text),
        ])
        #expect(config.noteProperties == ["modified", "created", "a", "b"])
    }

    @Test func movingAPropertyKeepsTheOrderAndTheFields() throws {
        var config = BaseConfig(fields: [
            FieldDefinition(id: "a", name: "A", type: .text),
            FieldDefinition(id: "b", name: "B", type: .text),
        ])
        config.moveProperty("modified", to: "b", after: true)
        #expect(config.noteProperties == ["created", "a", "b", "modified"])
        config.moveProperty("b", to: "a", after: false)
        #expect(config.noteProperties == ["created", "b", "a", "modified"])
        #expect(config.fields.map(\.id) == ["b", "a"])
        // A field added since goes last; the order survives a save.
        config.fields.append(FieldDefinition(id: "c", name: "C", type: .text))
        let decoded = try JSONDecoder().decode(BaseConfig.self, from: JSONEncoder().encode(config))
        #expect(decoded.noteProperties == ["created", "b", "a", "modified", "c"])
    }

    @Test func theDatesHideAsFieldsDo() {
        var config = BaseConfig(fields: [FieldDefinition(id: "a", name: "A", type: .text)])
        config.setHidden(true, "created")
        config.setHidden(true, "a")
        #expect(config.isHidden("created") && config.isHidden("a") && !config.isHidden("modified"))
        config.setHidden(false, "created")
        #expect(config.createdVisibility == nil)
    }
}
