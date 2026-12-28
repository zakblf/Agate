import VaultKit

extension FieldType {
    /// The SF Symbol drawn for a field of this type, on the Mac and the
    /// iPhone.
    var symbol: String {
        switch self {
        case .text: "text.alignleft"
        case .number: "number"
        case .rating: "star"
        case .date: "calendar"
        case .select: "chevron.down.circle"
        case .multiSelect: "tag"
        case .checkbox: "checkmark.square"
        case .url: "link"
        case .image: "photo"
        case .link: "arrow.up.right.square"
        }
    }
}

extension FieldDefinition {
    /// What a card shows for a field the note has no value for.
    static let noValue = "—"

    /// The symbol drawn next to the field's name.
    var symbol: String { id == "title" ? "textformat" : type.symbol }
}
