import SwiftUI
import VaultKit

// What the Options panels of the Mac and the iPhone share: the layouts
// drawn small, the words of a choice, the filters being edited, and
// moving a line to another place.

/// A layout in miniature, in fine gray lines: lines with their box, a
/// grid of cards with their covers, or a table with its header; what
/// marks it in the accent once chosen.
struct LayoutPreview: View {
    let type: ViewType
    let isOn: Bool

    var body: some View {
        Canvas { context, size in
            let x0 = (size.width - 72) / 2
            let y0 = (size.height - 44) / 2
            let mark = GraphicsContext.Shading.color(isOn ? Theme.accent : Color.primary.opacity(0.4))
            let line = GraphicsContext.Shading.color(Color.primary.opacity(0.22))
            let ink = GraphicsContext.Shading.color(Color.primary.opacity(0.3))
            let faint = GraphicsContext.Shading.color(Color.primary.opacity(0.14))
            func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double) -> CGRect {
                CGRect(x: x0 + x, y: y0 + y, width: w, height: h)
            }
            func bar(_ x: Double, _ y: Double, _ w: Double, _ shading: GraphicsContext.Shading) {
                context.fill(Path(roundedRect: rect(x, y, w, 2.4), cornerRadius: 1.2), with: shading)
            }
            switch type {
            case .list:
                for row in 0..<4 {
                    let y = 4 + Double(row) * 11
                    context.stroke(Path(roundedRect: rect(2, y, 5, 5), cornerRadius: 1.3),
                                   with: row == 0 ? mark : line, lineWidth: 1)
                    bar(11, y + 1.3, [34, 26, 30, 22][row], row == 0 && isOn ? mark : ink)
                    bar(58, y + 1.3, 12, faint)
                }
            case .cards:
                // Two wide cards side by side: a cover, a title and a line.
                for column in 0..<2 {
                    let x = 2 + Double(column) * 36
                    context.stroke(Path(roundedRect: rect(x, 2, 32, 40), cornerRadius: 3), with: line, lineWidth: 1)
                    context.fill(Path(roundedRect: rect(x + 2.5, 4.5, 27, 15), cornerRadius: 2),
                                 with: column == 0 ? mark : faint)
                    bar(x + 3, 24, 20, ink)
                    bar(x + 3, 29.5, 14, faint)
                    bar(x + 3, 35, 17, faint)
                }
            case .table:
                context.stroke(Path(roundedRect: rect(2, 2, 68, 40), cornerRadius: 2.5), with: line, lineWidth: 1)
                var grid = Path()
                for y in [12.0, 22, 32] {
                    grid.move(to: CGPoint(x: x0 + 2, y: y0 + y))
                    grid.addLine(to: CGPoint(x: x0 + 70, y: y0 + y))
                }
                for x in [25.0, 48] {
                    grid.move(to: CGPoint(x: x0 + x, y: y0 + 2))
                    grid.addLine(to: CGPoint(x: x0 + x, y: y0 + 42))
                }
                context.stroke(grid, with: faint, lineWidth: 1)
                bar(6, 5.8, 12, mark)
                bar(29, 5.8, 10, ink)
                bar(52, 5.8, 12, ink)
                for row in 0..<3 {
                    let y = 15.8 + Double(row) * 10
                    bar(6, y, [14, 10, 12][row], faint)
                    bar(29, y, [8, 12, 9][row], faint)
                    bar(52, y, [11, 7, 13][row], faint)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

extension CoverFormat {
    /// The shape, as a symbol before its name.
    var symbol: String {
        switch self {
        case .landscape: "rectangle"
        case .square: "square"
        case .portrait: "rectangle.portrait"
        case .original: "photo"
        }
    }
}

extension FieldStyle {
    /// What the style looks like, under its name in the menu.
    var example: String {
        switch self {
        case .detailed: String(localized: "Each field's name above its value")
        case .inline: String(localized: "Each value after its field's icon")
        case .compact: String(localized: "The values one after another")
        }
    }
}

extension SortRule.Direction {
    var label: String {
        switch self {
        case .asc: String(localized: "Ascending")
        case .desc: String(localized: "Descending")
        }
    }
}

// MARK: Filters

/// The open view's filters as the Filter pages edit them, with those
/// still waiting for a value, which the view does not keep.
struct FilterDraft: Equatable {
    let viewID: String
    var rules: [FilterRule]
}

extension FilterRule {
    /// Whether it filters anything: it has its value, or needs none.
    var isComplete: Bool {
        !op.needsValue || !(value ?? "").trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Its condition and value, as its line on the Filter page shows them.
    func summary(on field: FieldDefinition) -> String {
        guard op.needsValue else { return op.label }
        let value = (value ?? "").trimmingCharacters(in: .whitespaces)
        guard !value.isEmpty else { return "\(op.label) …" }
        guard field.type == .checkbox else { return "\(op.label) \(value)" }
        return op.label + " " + (value == "true" ? String(localized: "Checked") : String(localized: "Unchecked"))
    }
}

// MARK: Reordering

/// Reordering for the Options rows, the views' and the fields', as the
/// sidebar moves a base: the dragged row is lifted and follows the
/// pointer or the finger, the others slide aside on `Theme.motion`, and
/// the gap left where it will land takes the light accent
/// (`Theme.accentFill`), as every place a drag will land does.
struct PanelReorder {
    private(set) var id: String?
    private(set) var order: [String] = []
    private(set) var offset: CGFloat = 0
    private var startIndex: Int?
    private var index: Int?

    var didMove: Bool { startIndex != index }

    mutating func begin(_ id: String, in order: [String]) {
        guard let index = order.firstIndex(of: id) else { return }
        self.id = id
        self.order = order
        self.startIndex = index
        self.index = index
    }

    mutating func update(translation: CGFloat, step: CGFloat) {
        guard let index, let startIndex else { return }
        let target = min(max(startIndex + Int((translation / step).rounded()), 0), order.count - 1)
        if target != index {
            withAnimation(Theme.motion) {
                order.insert(order.remove(at: index), at: target)
                self.index = target
            }
        }
        offset = translation - CGFloat(target - startIndex) * step
    }
}
