import Foundation

/// What VaultKit says to the user, translated from its `Resources`: error
/// messages, the names of layouts, field types and filter conditions, and
/// what a new note is called.
public enum L10n {
    public static func string(_ key: String.LocalizationValue) -> String {
        String(localized: key, bundle: .module)
    }

    /// A new note's title, and its file's name, before one is typed.
    public static var untitled: String { string("Untitled") }
}
