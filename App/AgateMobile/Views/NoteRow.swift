import SwiftUI
import VaultKit

/// A note in a List: its picture when it has one, its title, and the
/// fields it has a value for. Large, the plain texts and dates follow each
/// other on a gray line and the other values wrap under it, each in its
/// pill. Compact, every value is a pill on one line that scrolls, so the
/// lines all keep one height.
struct NoteRow: View {
    @Environment(MobileModel.self) private var model
    let item: BaseItem
    let fields: [FieldDefinition]
    let image: URL?
    let size: RowSize
    let isChecked: Bool
    /// Its base and its date, in Recent.
    var source: NoteSource?
    /// The start of its text, in Recent: the lines of a large row.
    var excerpt: String?
    /// Opens the note, from the values that scroll, which keep the taps.
    let open: () -> Void
    /// The values of a compact row have left their start.
    @State private var isScrolled = false

    var body: some View {
        switch size {
        case .large: large
        case .compact: compact
        }
    }

    private var large: some View {
        let values = values
        let texts = values.compactMap(\.plainText)
        let pills = values.filter { $0.plainText == nil }
        return HStack(alignment: .top, spacing: 14) {
            if let image { RowPicture(url: image, size: CGSize(width: 74, height: 98), radius: Theme.cardRadius).id(image) }
            VStack(alignment: .leading, spacing: 5) {
                title(lines: 2)
                if let source { SourceLine(source: source).font(.footnote) }
                if let excerpt {
                    Text(excerpt)
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                if !texts.isEmpty {
                    Text(texts.joined(separator: " · "))
                        .font(.footnote)
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)
                }
                if !pills.isEmpty {
                    FlowLayout(spacing: 6, lineSpacing: 6) {
                        ForEach(pills) { ValuePill(value: $0) }
                    }
                    .padding(.top, 3)
                }
            }
            .frame(maxWidth: .infinity, minHeight: image == nil ? nil : 98, alignment: .leading)
        }
        .padding(.vertical, 12)
        .contentShape(.rect)
    }

    private var compact: some View {
        let values = values
        return HStack(spacing: 12) {
            if let image { RowPicture(url: image, size: CGSize(width: 48, height: 48), radius: 12).id(image) }
            VStack(alignment: .leading, spacing: 6) {
                title(lines: 1)
                if let source { SourceLine(source: source).font(.caption) }
                if !values.isEmpty {
                    ScrollView(.horizontal) {
                        HStack(spacing: 6) {
                            ForEach(values) { ValuePill(value: $0) }
                        }
                        .contentShape(.rect)
                        .onTapGesture(perform: open)
                    }
                    .scrollIndicators(.hidden)
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                    .scrollEdgeEffectHidden(true, for: .all)
                    .contentMargins(.trailing, Self.fade, for: .scrollContent)
                    .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.x > 1 } action: { isScrolled = $1 }
                    // The values fade out at an end that has more.
                    .mask {
                        HStack(spacing: 0) {
                            LinearGradient(colors: [isScrolled ? .clear : .black, .black], startPoint: .leading, endPoint: .trailing)
                                .frame(width: Self.fade)
                            Color.black
                            LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: Self.fade)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
    }

    private static let fade: CGFloat = 32

    private func title(lines: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(item.title)
                .font(.body.weight(.semibold))
                .strikethrough(isChecked)
                .foregroundStyle(isChecked ? Theme.secondaryText : Color.primary)
                .lineLimit(lines)
                .multilineTextAlignment(.leading)
            // A note locked on its own carries its padlock, as in the
            // Table and on cards.
            if item.isLocked { KindMark(item: item) }
        }
    }

    // MARK: Values

    private var values: [RowValue] {
        fields.flatMap { field -> [RowValue] in
            guard let value = ViewEngine.value(of: item, field: field.id) else { return [] }
            func one(_ kind: RowValue.Kind) -> [RowValue] { [RowValue(id: field.id, kind: kind)] }
            if let line = value.nestedLine { return one(.text(line, symbol: nil)) }
            let text = value.textValue ?? ""
            switch field.type {
            case .select:
                return text.isEmpty ? [] : one(.option(text, model.tagColor(text)))
            case .multiSelect:
                return value.listValue.enumerated().map { index, option in
                    RowValue(id: "\(field.id)/\(index)", kind: .option(option, model.tagColor(option)))
                }
            case .rating:
                return value.stars > 0 ? one(.stars(value.stars)) : []
            case .checkbox:
                return value.boolValue == true ? one(.checked(field.name)) : []
            case .number:
                return text.isEmpty ? [] : one(.number(text, name: field.name))
            case .url:
                guard let url = PropertyLink.url(for: text) else { return text.isEmpty ? [] : one(.text(text, symbol: nil)) }
                return one(.link(PropertyLink.label(for: text), url))
            case .date:
                return one(.text(dateLabel(text, field: field.id), symbol: "calendar"))
            case .text, .image, .link:
                return text.isEmpty ? [] : one(.text(text, symbol: nil))
            }
        }
    }

    private func dateLabel(_ text: String, field: String) -> String {
        switch field {
        case "created": item.created.compactLabel
        case "modified": item.modified.compactLabel
        default: DateParsing.parse(text)?.shortLabel ?? text
        }
    }
}

/// Where a note is and when it changed, as Recent says it.
struct NoteSource: Equatable {
    /// Its base's name, with its icon's text; nil when it is not shown.
    var base: String?
    var icon: String?
    var date: String?
}

/// The base after its icon, then the date, which a card too narrow for both
/// leaves out.
struct SourceLine: View {
    let source: NoteSource

    var body: some View {
        Group {
            if let base = source.base, let date = source.date {
                ViewThatFits(in: .horizontal) {
                    line(base, date)
                    line(base, nil)
                }
            } else {
                line(source.base, source.date)
            }
        }
        .foregroundStyle(Theme.secondaryText)
        .accessibilityElement(children: .combine)
    }

    private func line(_ base: String?, _ date: String?) -> some View {
        HStack(spacing: 4) {
            if let base {
                BaseIcon(icon: source.icon, size: 11)
                Text(base).lineLimit(1)
            }
            if base != nil, date != nil { Text(verbatim: "·") }
            if let date { Text(date).lineLimit(1) }
        }
    }
}

/// One value of a List's line.
private struct RowValue: Identifiable {
    enum Kind {
        case option(String, Color)
        case stars(Int)
        case checked(String)
        case number(String, name: String)
        case link(String, URL)
        case text(String, symbol: String?)
    }

    let id: String
    let kind: Kind

    /// Said on the gray line of a large row rather than in a pill.
    var plainText: String? {
        if case .text(let text, _) = kind { text } else { nil }
    }
}

/// A value in its pill: a choice in its color, as everywhere, and any
/// other in an outline.
private struct ValuePill: View {
    @Environment(\.openURL) private var openURL
    let value: RowValue

    var body: some View {
        switch value.kind {
        case .option(let name, let color):
            TagChip(tag: name, color: color)
        case .stars(let count):
            outline(symbol: "star.fill", symbolColor: .yellow, "\(count)")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("\(count) stars"))
        case .checked(let name):
            outline(symbol: "checkmark", name)
        case .number(let number, let name):
            outline(name: name, number)
        case .link(let label, let url):
            // Opens in Safari rather than the note: the tap is taken before
            // the row's own.
            outline(symbol: "link", label)
                .contentShape(.capsule)
                .highPriorityGesture(TapGesture().onEnded { openURL(url) })
                .accessibilityAddTraits(.isLink)
        case .text(let text, let symbol):
            // The row scrolls: a long text would push the others away.
            outline(symbol: symbol, text.count > 40 ? text.prefix(38) + "…" : text)
        }
    }

    private func outline(
        symbol: String? = nil, symbolColor: Color = Theme.secondaryText, name: String? = nil, _ text: String
    ) -> some View {
        HStack(spacing: 4) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption2)
                    .foregroundStyle(symbolColor)
                    .accessibilityHidden(true)
            }
            if let name { Text(name).foregroundStyle(Theme.tertiaryText) }
            Text(text)
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(Theme.secondaryText)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(minHeight: 22)
        .overlay { Capsule().strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
    }
}

/// The picture at the start of a List's line and of a Table's, cropped to its frame; gone,
/// with its room, when it cannot be read.
struct RowPicture: View {
    let url: URL
    let size: CGSize
    let radius: CGFloat
    @State private var isMissing = false

    var body: some View {
        if !isMissing {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            CoverImage(url: url, maxPixel: Self.maxPixel)
                .frame(width: size.width, height: size.height)
                .clipShape(shape)
                .overlay { shape.strokeBorder(Theme.border, lineWidth: Theme.lineWidth) }
                .accessibilityHidden(true)
                .task {
                    let image = await CoverCache.shared.load(url, maxPixel: Self.maxPixel)
                    if image == nil, !Task.isCancelled { isMissing = true }
                }
        }
    }

    private static let maxPixel = 400
}
