import Foundation

/// How many notes, bases or items, said in the user's language: "1 note",
/// "12 notes", "83 notes in 15 bases".
enum Counts {
    static func notes(_ count: Int) -> String {
        count == 1 ? String(localized: "1 note") : String(localized: "\(count) notes")
    }

    static func bases(_ count: Int) -> String {
        count == 1 ? String(localized: "1 base") : String(localized: "\(count) bases")
    }

    static func tabs(_ count: Int) -> String {
        count == 1 ? String(localized: "1 Tab") : String(localized: "\(count) Tabs")
    }

    static func items(_ count: Int) -> String {
        count == 1 ? String(localized: "1 item") : String(localized: "\(count) items")
    }

    static func attachments(_ count: Int) -> String {
        count == 1 ? String(localized: "1 attachment") : String(localized: "\(count) attachments")
    }

    static func templates(_ count: Int) -> String {
        count == 1 ? String(localized: "1 template") : String(localized: "\(count) templates")
    }

    static func files(_ count: Int) -> String {
        count == 1 ? String(localized: "1 file") : String(localized: "\(count) files")
    }

    /// As a title over a list: "1 Base", "4 Bases".
    static func basesTitle(_ count: Int) -> String {
        count == 1 ? String(localized: "1 Base") : String(localized: "\(count) Bases")
    }

    /// The files an import leaves in the original folder.
    static func filesStayingBehind(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 file stays behind, such as a canvas or a file no note uses.")
            : String(localized: "\(count) files stay behind, such as canvases or files no note uses.")
    }

    static func notesLinkingHere(_ count: Int) -> String {
        count == 1 ? String(localized: "1 note links here") : String(localized: "\(count) notes link here")
    }

    static func downloading(_ count: Int) -> String {
        count == 1 ? String(localized: "Downloading 1 file") : String(localized: "Downloading \(count) files")
    }

    /// "83 notes in 15 bases".
    static func notes(_ notes: Int, inBases bases: Int) -> String {
        String(localized: "\(Self.notes(notes)) in \(Self.bases(bases))", comment: "The notes of a vault, then its bases: “83 notes in 15 bases”")
    }

    static func lines(_ count: Int) -> String {
        count == 1 ? String(localized: "1 line") : String(localized: "\(count) lines")
    }

    static func columns(_ count: Int) -> String {
        count == 1 ? String(localized: "1 column") : String(localized: "\(count) columns")
    }

    /// Values in a CSV column that do not fit its chosen type.
    static func valuesStayingAsText(_ count: Int) -> String {
        count == 1
            ? String(localized: "1 value stays as text")
            : String(localized: "\(count) values stay as text")
    }
}
