import AppKit
import VaultKit

/// What VoiceOver says for the notes the views draw themselves: the List,
/// Cards, Board, Checklist and Table draw their rows in one pass, with no
/// text views for VoiceOver to read.
extension BaseItem {
    /// The title, then whether it is locked, its tags and the start of its
    /// text.
    var spokenLabel: String {
        var parts = [title.isEmpty ? L10n.untitled : title]
        if isClosed { parts.append(String(localized: "Locked")) }
        if !tags.isEmpty { parts.append(tags.map { "#" + $0 }.joined(separator: " ")) }
        if !isClosed, !excerpt.isEmpty { parts.append(String(excerpt.prefix(160))) }
        return parts.joined(separator: ", ")
    }
}

extension NSView {
    /// Makes a drawn view one element VoiceOver reads.
    func speak(_ label: String, role: NSAccessibility.Role = .cell) {
        setAccessibilityElement(true)
        setAccessibilityRole(role)
        setAccessibilityLabel(label)
    }
}

extension GridCell.Content {
    var spokenLabel: String {
        switch self {
        case .title(let item):
            return item.spokenLabel
        case .value(let item, let field):
            let value = ViewEngine.value(of: item, field: field.id)?.textValue ?? String(localized: "Empty")
            return "\(field.name): \(value)"
        case .group(let value, let field, let count):
            return "\(field.name): \(value ?? String(localized: "None")), \(Counts.notes(count))"
        case .new:
            return String(localized: "New Note")
        case .totalsTitle(let count):
            return Counts.notes(count)
        case .total(let text):
            return text ?? ""
        }
    }
}
