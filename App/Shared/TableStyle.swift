import Foundation

/// How a table is drawn: in a frame, with its lines, or its values alone on
/// the page. Both are in the apps only while one is being chosen.
enum TableStyle: String, CaseIterable {
    case framed, open

    static let key = "tableStyle"

    static var current: TableStyle {
        get { UserDefaults.standard.string(forKey: key).flatMap(TableStyle.init) ?? .framed }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: key) }
    }
}
