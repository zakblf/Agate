import Foundation
import Testing
@testable import VaultKit

/// The examples of `docs/format`, read the way the app reads them, so a
/// page that says something the app would read otherwise breaks the
/// build. An example is a code block whose info string names what it is:
/// ```` ```json base.json ````, ```` ```json vault.json ```` or
/// ```` ```markdown note ````.
@Suite struct FormatDocsTests {
    struct Example {
        var page: String
        var label: String
        var text: String
    }

    /// `docs/format`, from this file: Packages/VaultKit/Tests/VaultKitTests.
    static let folder = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("docs/format")

    static let pages = [
        "README.md", "vault.md", "notes.md", "bases.md", "fields.md", "views.md",
        "locking.md", "sync.md", "writing-safely.md", "recipes.md",
    ]

    /// Every labeled example of every page, in the pages' order. Blocks
    /// fenced with more than three backticks only show other blocks.
    static func examples() throws -> [Example] {
        var result: [Example] = []
        for page in pages {
            let text = try String(contentsOf: folder.appendingPathComponent(page), encoding: .utf8)
            var fence: String?
            var label = ""
            var lines: [String] = []
            for line in text.components(separatedBy: "\n") {
                if let open = fence {
                    if line.trimmingCharacters(in: .whitespaces) == open {
                        if !label.isEmpty {
                            result.append(Example(page: page, label: label, text: lines.joined(separator: "\n") + "\n"))
                        }
                        fence = nil
                    } else {
                        lines.append(line)
                    }
                } else if line.hasPrefix("```") {
                    let ticks = String(line.prefix { $0 == "`" })
                    let info = line.dropFirst(ticks.count).split(separator: " ").map(String.init)
                    fence = ticks
                    label = ticks.count == 3 && info.count >= 2 ? info[1] : ""
                    lines = []
                }
            }
            #expect(fence == nil, "\(page): a code block is never closed")
        }
        return result
    }

    @Test func everyPageIsThereWithItsExamples() throws {
        for page in Self.pages {
            #expect(FileManager.default.fileExists(atPath: Self.folder.appendingPathComponent(page).path), "\(page) is missing")
        }
        let labels = try Self.examples().map(\.label)
        #expect(labels.filter { $0 == "base.json" }.count >= 3)
        #expect(labels.contains("vault.json"))
        #expect(labels.filter { $0 == "note" }.count >= 3)
        #expect(Set(labels).isSubset(of: ["base.json", "vault.json", "note"]), "an example has an unknown label")
    }

    /// Each `base.json` opens with no key unknown, nothing dropped or read
    /// as a default, and its views name fields the base has.
    @Test func baseExamplesReadAsWritten() throws {
        for example in try Self.examples() where example.label == "base.json" {
            let place = "\(example.page), base.json"
            let data = Data(example.text.utf8)
            let config = try JSONCoding.decode(BaseConfig.self, from: data)
            #expect(config.unknownKeys.isEmpty, "\(place): a key or a rule the app doesn't know")
            let written = try JSONSerialization.jsonObject(with: data)
            Self.expectKept(written, in: try JSONSerialization.jsonObject(with: JSONCoding.encode(config)), at: place)

            // Values an unknown word would quietly turn into a default.
            let object = written as? [String: Any] ?? [:]
            for field in object["fields"] as? [[String: Any]] ?? [] {
                let type = field["type"] as? String ?? ""
                #expect(FieldType(rawValue: type) != nil, "\(place): unknown field type \(type)")
                if let visibility = field["visibility"] as? String {
                    #expect(FieldVisibility(rawValue: visibility) != nil, "\(place): unknown visibility \(visibility)")
                }
            }
            for view in object["views"] as? [[String: Any]] ?? [] {
                let type = view["type"] as? String ?? ""
                #expect(ViewType(rawValue: type) != nil, "\(place): unknown view type \(type)")
                if let format = view["coverFormat"] as? String {
                    #expect(CoverFormat(rawValue: format) != nil, "\(place): unknown cover format \(format)")
                }
                if let style = view["fieldStyle"] as? String {
                    #expect(FieldStyle(rawValue: style) != nil, "\(place): unknown field style \(style)")
                }
                if let open = view["open"] as? String {
                    #expect(OpenMode(rawValue: open) != nil, "\(place): unknown open mode \(open)")
                }
            }
            if let color = object["color"] as? String {
                #expect(Self.colors.contains(color), "\(place): unknown color \(color)")
            }

            let fieldIDs = config.fields.map(\.id)
            #expect(Set(fieldIDs).count == fieldIDs.count, "\(place): two fields share an id")
            #expect(fieldIDs.allSatisfy { !ViewEngine.isBuiltIn($0) }, "\(place): a field takes a reserved id")
            #expect(Set(config.views.map(\.id)).count == config.views.count, "\(place): two views share an id")
            let known = Set(fieldIDs + ["title", "created", "modified"])
            for view in config.views {
                var named: [String] = view.show ?? []
                named += (view.sort ?? []).map(\.field)
                named += (view.filter ?? []).map(\.field)
                named += [view.groupBy, view.cover, view.checkbox].compactMap { $0 }
                for id in named {
                    #expect(known.contains(id), "\(place): view \(view.id) names no field of the base, \(id)")
                }
                if let id = view.checkbox { #expect(config.field(id)?.type == .checkbox, "\(place): \(view.id)'s checkbox") }
                if let id = view.cover { #expect(config.field(id)?.type == .image, "\(place): \(view.id)'s cover") }
            }
        }
    }

    @Test func vaultExamplesReadAsWritten() throws {
        for example in try Self.examples() where example.label == "vault.json" {
            let data = Data(example.text.utf8)
            let config = try JSONCoding.decode(VaultConfig.self, from: data)
            #expect(config.unknownKeys.isEmpty, "\(example.page): a key the app doesn't know")
            let written = try JSONSerialization.jsonObject(with: data)
            Self.expectKept(written, in: try JSONSerialization.jsonObject(with: JSONCoding.encode(config)), at: "\(example.page), vault.json")
            for color in config.tagColors.values {
                #expect(Self.colors.contains(color), "\(example.page): unknown color \(color)")
            }
        }
    }

    /// Each note's properties are read, take the shape of the fields of
    /// the `base.json` shown before it on the same page, and come back
    /// byte for byte when the note is written again.
    @Test func noteExamplesKeepTheirValues() throws {
        var fields: [FieldDefinition] = []
        var page = ""
        for example in try Self.examples() {
            if example.page != page {
                page = example.page
                fields = []
            }
            if example.label == "base.json" {
                fields = try JSONCoding.decode(BaseConfig.self, from: Data(example.text.utf8)).fields
                continue
            }
            guard example.label == "note" else { continue }
            let note = NoteCodec.decode(example.text)
            #expect(!note.frontmatter.isEmpty, "\(page): a note's properties can't be read")
            #expect(note.created != nil, "\(page): a note has no created date")
            #expect(try NoteCodec.encode(note) == example.text, "\(page): a note isn't written back as it was")
            for field in fields {
                guard let value = note.frontmatter[field.id] else { continue }
                let place = "\(page): \(field.id)"
                switch field.type {
                case .number, .rating:
                    var isNumber = false
                    if case .number = value { isNumber = true }
                    #expect(isNumber, "\(place) is not a number")
                case .checkbox:
                    #expect(value.boolValue != nil, "\(place) is not true or false")
                case .multiSelect:
                    var isList = false
                    if case .list = value { isList = true }
                    #expect(isList, "\(place) is not a list")
                case .date:
                    #expect(value.textValue.flatMap(DateParsing.parse) != nil, "\(place) is not a date")
                case .select:
                    #expect(field.options?.contains(value.textValue ?? "") ?? true, "\(place) is not one of the options")
                default:
                    break
                }
            }
        }
    }

    /// The colors the pages list, as `base.json` and `vault.json` keep them.
    static let colors: Set<String> = ["orange", "red", "pink", "purple", "blue", "teal", "green", "yellow", "gray"]

    /// Records every key of `written` that `read`, the same settings
    /// decoded and encoded again, no longer has: one the app would drop.
    static func expectKept(_ written: Any, in read: Any, at path: String) {
        if let written = written as? [String: Any] {
            guard let read = read as? [String: Any] else {
                Issue.record("\(path) is not read back as an object")
                return
            }
            for (key, value) in written {
                guard let kept = read[key] else {
                    Issue.record("\(path).\(key) is dropped")
                    continue
                }
                expectKept(value, in: kept, at: "\(path).\(key)")
            }
        } else if let written = written as? [Any] {
            guard let read = read as? [Any], read.count == written.count else {
                Issue.record("\(path) is not read back with as many items")
                return
            }
            for (index, value) in written.enumerated() {
                expectKept(value, in: read[index], at: "\(path)[\(index)]")
            }
        }
    }
}
