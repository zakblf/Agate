import SwiftUI
import VaultKit

// Home's wall and settings, shared by the Mac and the iPhone: the kinds
// of notes it shows, its settings, how its notes are laid in columns, and
// how a picture or a page of text is drawn on it. Each platform loads the
// pictures and fills in the words.

/// The kinds of notes the wall shows, as the toolbar names them.
enum WallKind: String, CaseIterable {
    case all, pictures, notes, files

    var title: String {
        switch self {
        case .all: String(localized: "All")
        case .pictures: String(localized: "Pictures")
        case .notes: String(localized: "Notes")
        case .files: String(localized: "Files")
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .pictures: "photo"
        case .notes: "doc.text"
        case .files: "doc"
        }
    }

    /// What the wall says when none of its notes are of this kind.
    var emptyMessage: String {
        switch self {
        case .all: String(localized: "No notes yet.")
        case .pictures: String(localized: "No pictures among the recent notes.")
        case .notes: String(localized: "No notes of text among the recent ones.")
        case .files: String(localized: "No PDFs among the recent notes.")
        }
    }

    /// Whether a note is of this kind: a note with a cover is a note,
    /// pictures are pictures.
    func holds(_ item: BaseItem) -> Bool {
        switch self {
        case .all: true
        case .files: item.kind == .pdf
        case .pictures: item.kind == .image
        case .notes: item.kind != .pdf && item.kind != .image
        }
    }
}

/// What Home's settings are set to.
struct HomePrefs: Codable, Equatable {
    /// The wall's columns on the Mac; an iPhone's wall has two.
    var columns = 5
    /// The columns of an iPhone's folders: two or three.
    var folderColumns = 2
    #if os(iOS)
    var spacing: Double = 12
    #else
    var spacing: Double = 20
    #endif
    var showsFavorites = true
    /// Whether an iPhone's Home shows the recent notes.
    var showsRecent = true
    var sort = Sort.modified
    var showsTitle = true
    var showsBase = true
    var showsDate = true
    var showsExcerpt = true

    init() {}

    /// Settings kept before a setting was added keep their values, the new
    /// one its default.
    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let start = HomePrefs()
        columns = try values.decodeIfPresent(Int.self, forKey: .columns) ?? start.columns
        folderColumns = try values.decodeIfPresent(Int.self, forKey: .folderColumns) ?? start.folderColumns
        spacing = try values.decodeIfPresent(Double.self, forKey: .spacing) ?? start.spacing
        showsFavorites = try values.decodeIfPresent(Bool.self, forKey: .showsFavorites) ?? start.showsFavorites
        showsRecent = try values.decodeIfPresent(Bool.self, forKey: .showsRecent) ?? start.showsRecent
        sort = try values.decodeIfPresent(Sort.self, forKey: .sort) ?? start.sort
        showsTitle = try values.decodeIfPresent(Bool.self, forKey: .showsTitle) ?? start.showsTitle
        showsBase = try values.decodeIfPresent(Bool.self, forKey: .showsBase) ?? start.showsBase
        showsDate = try values.decodeIfPresent(Bool.self, forKey: .showsDate) ?? start.showsDate
        showsExcerpt = try values.decodeIfPresent(Bool.self, forKey: .showsExcerpt) ?? start.showsExcerpt
    }

    enum Sort: String, Codable, CaseIterable {
        case modified, created

        var title: String {
            switch self {
            case .modified: String(localized: "Modified")
            case .created: String(localized: "Created")
            }
        }
    }
}

/// Every vault's Home settings, read once from the defaults, kept there.
@MainActor @Observable
final class HomePrefsStore {
    static let shared = HomePrefsStore()
    private var prefs: [String: HomePrefs] = [:]
    /// What the disk holds, read once: every card asks for it.
    @ObservationIgnored private var kept: [String: HomePrefs] = [:]

    private static func key(_ vault: String) -> String { "home." + vault }
    /// Where the settings were kept before Home had its own name.
    private static func earlierKey(_ vault: String) -> String { "prototype.home." + vault }

    func prefs(for vault: String) -> HomePrefs {
        if let known = prefs[vault] ?? kept[vault] { return known }
        let defaults = UserDefaults.standard
        let data = defaults.data(forKey: Self.key(vault)) ?? defaults.data(forKey: Self.earlierKey(vault))
        let read = data.flatMap { try? JSONDecoder().decode(HomePrefs.self, from: $0) } ?? HomePrefs()
        kept[vault] = read
        return read
    }

    func set(_ new: HomePrefs, for vault: String) {
        prefs[vault] = new
        if let data = try? JSONEncoder().encode(new) { UserDefaults.standard.set(data, forKey: Self.key(vault)) }
    }
}

/// When a note changed, as a date: "Today", "Yesterday", then the day,
/// with the year when it is not this one.
func homeDate(_ date: Date) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return String(localized: "Today") }
    if calendar.isDateInYesterday(date) { return String(localized: "Yesterday") }
    if calendar.isDate(date, equalTo: Date(), toGranularity: .year) {
        return date.formatted(.dateTime.day().month(.abbreviated))
    }
    return date.formatted(.dateTime.day().month(.abbreviated).year())
}

extension BaseItem {
    /// The start of the text without its Markdown and its links, for a
    /// glance: "[a](https://…)" reads "a".
    var plainExcerpt: String {
        var text = excerpt
        for (pattern, template) in [
            (#"!?\[([^\]]*)\]\([^)]*\)"#, "$1"),
            (#"\(?https?://\S+\)?"#, ""),
            (#"[#*_`>\[\]]+"#, ""),
            (#"\s+"#, " "),
        ] {
            text = text.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return text.trimmingCharacters(in: .whitespaces)
    }
}

/// A note's checklist, as the wall shows it.
enum WallChecklist {
    /// The text's checklist, when it holds two items or more.
    static func rows(_ text: String) -> [(text: String, done: Bool)]? {
        var rows: [(text: String, done: Bool)] = []
        for line in text.split(separator: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let lower = trimmed.lowercased()
            if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("* [ ] ") {
                rows.append((String(trimmed.dropFirst(6)), false))
            } else if lower.hasPrefix("- [x] ") || lower.hasPrefix("* [x] ") {
                rows.append((String(trimmed.dropFirst(6)), true))
            }
        }
        return rows.count >= 2 ? rows : nil
    }
}

/// How many columns a note of the wall takes.
struct WallSpan: LayoutValueKey {
    static let defaultValue = 1
}

/// Whether a note on the wall may grow as tall as it must: a page may; a
/// picture, which is cut at its sides to grow, only a little.
struct WallStretches: LayoutValueKey {
    static let defaultValue = false
}

/// Columns of one width, the notes in their order each in the shortest
/// column, the leftmost on a tie. A wide note goes over the two lowest
/// columns side by side. A hole beside a page's top: the page widens over
/// it. Otherwise, when one column ends higher, the note that ends it grows
/// down to the other: a page as far as it must, a picture by a quarter of
/// its height at most, past which a small hole stays.
struct WallLayout: Layout {
    var columns: Int
    var spacing: CGFloat

    private func arrange(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let count = max(columns, 1)
        let columnWidth = max((width - spacing * CGFloat(count - 1)) / CGFloat(count), 1)
        var bottoms = Array(repeating: CGFloat(0), count: count)
        /// The note that ends each column.
        var last: [Int?] = Array(repeating: nil, count: count)
        var frames = Array(repeating: CGRect.zero, count: subviews.count)

        func x(_ column: Int) -> CGFloat { CGFloat(column) * (columnWidth + spacing) }
        func top(_ start: Int, _ span: Int) -> CGFloat { bottoms[start..<(start + span)].max() ?? 0 }

        for index in subviews.indices {
            let span = min(max(subviews[index][WallSpan.self], 1), count)
            // The lowest columns side by side, the leftmost on a tie.
            let start = (0...(count - span)).min { top($0, span) < top($1, span) - 0.5 } ?? 0
            let covered = start..<(start + span)
            // A hole that starts beside a page's top: the page widens over
            // it, as tall as its text is at that width.
            for column in covered where bottoms[column] < top(start, span) - 0.5 {
                for side in [column - 1, column + 1] where covered.contains(side) {
                    guard let end = last[side], subviews[end][WallStretches.self],
                          abs(frames[end].minY - bottoms[column]) <= 4,
                          abs(frames[end].minX - x(side)) < 0.5, abs(frames[end].width - columnWidth) < 0.5
                    else { continue }
                    let wide = CGRect(x: min(x(side), x(column)), y: frames[end].minY, width: columnWidth * 2 + spacing, height: 0)
                    let height = subviews[end].sizeThatFits(ProposedViewSize(width: wide.width, height: nil)).height
                    frames[end] = CGRect(x: wide.minX, y: wide.minY, width: wide.width, height: height)
                    bottoms[side] = frames[end].maxY + spacing
                    bottoms[column] = bottoms[side]
                    last[column] = end
                    break
                }
            }
            let top = top(start, span)
            for column in covered where bottoms[column] < top - 0.5 {
                guard let end = last[column] else { continue }
                let gap = top - bottoms[column]
                // A page grows as far as it must; a picture, cut at its
                // sides, by a quarter of its height at most.
                if subviews[end][WallStretches.self] || gap <= frames[end].height * 0.25 {
                    frames[end].size.height += gap
                }
            }
            let itemWidth = columnWidth * CGFloat(span) + spacing * CGFloat(span - 1)
            let height = subviews[index].sizeThatFits(ProposedViewSize(width: itemWidth, height: nil)).height
            frames[index] = CGRect(x: x(start), y: top, width: itemWidth, height: height)
            for column in covered {
                bottoms[column] = top + height + spacing
                last[column] = index
            }
        }
        return (frames, max((bottoms.max() ?? 0) - spacing, 0))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 900
        return CGSize(width: width, height: arrange(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = arrange(width: bounds.width, subviews: subviews).frames
        for (index, frame) in frames.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

// MARK: Cards

/// A picture at its own shape, as wide as the card, cut at its sides only
/// when the wall makes it a little taller; at its foot, behind its words
/// in white, the picture blurs, a little at the top of that band and more
/// toward the bottom, under a light shade.
struct WallPictureArt<Caption: View>: View {
    let image: Image
    /// Width over height.
    let aspect: CGFloat
    /// Whether words show at its foot: without them, no blur either.
    let hasCaption: Bool
    @ViewBuilder let caption: Caption
    /// The height of the words at the foot, so the blur covers them alone.
    @State private var captionHeight: CGFloat = 60

    var body: some View {
        let picture = image.resizable().aspectRatio(contentMode: .fill)
        // Its own shape, unless the wall makes it taller: then it fills
        // that height, cut at its sides.
        Color.clear
            .aspectRatio(aspect, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { picture }
            .overlay {
                if hasCaption {
                    GeometryReader { proxy in
                        BlurredFoot(
                            picture: picture, size: proxy.size,
                            // Behind the words, a little taller.
                            band: captionHeight + 36, shade: .black.opacity(0.28))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                    .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottom) {
                if hasCaption {
                    VStack(alignment: .leading, spacing: 3) {
                        caption
                    }
                    .foregroundStyle(.white)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { captionHeight = $0 }
                }
            }
    }
}

/// The foot of a picture, blurred a little at the top of a band and more
/// toward its bottom, under a shade that comes in as gently: behind the
/// words of a card, or, stronger and with no place where it starts, where a
/// note's banner melts into the page.
struct BlurredFoot<Picture: View>: View {
    let picture: Picture
    /// The size of the whole picture.
    let size: CGSize
    /// How tall the band is.
    let band: CGFloat
    let shade: Color
    /// Whether the picture ends there, gone into the page.
    var melts = false

    /// Each blur, and where in the band it comes in and is whole.
    private var blurs: [(radius: CGFloat, from: CGFloat, to: CGFloat)] {
        melts
            ? [(1.5, 0, 0.3), (4, 0.1, 0.42), (10, 0.2, 0.58), (24, 0.32, 0.75)]
            : [(2, 0, 0.35), (8, 0.25, 0.65), (16, 0.55, 1)]
    }

    var body: some View {
        let height = max(size.height, 1)
        let band = min(band, height)
        let top = 1 - band / height
        ZStack(alignment: .bottom) {
            ForEach(blurs, id: \.radius) { layer in
                picture.frame(width: size.width, height: height).clipped()
                    .blur(radius: layer.radius, opaque: true)
                    .mask(Self.mask(top, height: 1 - top, from: layer.from, to: layer.to))
            }
            FootShade(color: shade, melts: melts)
                .frame(height: band)
        }
        .frame(height: band, alignment: .bottom)
        .clipped()
        .flattened()
    }

    /// A mask over the band starting at `top` (a fraction of the picture,
    /// `height` of it tall): clear down to `from` of the band, whole from
    /// `to`, eased between.
    private static func mask(_ top: CGFloat, height: CGFloat, from: CGFloat, to: CGFloat) -> LinearGradient {
        let start = top + height * from, end = top + height * to
        return LinearGradient(
            stops: [
                .init(color: .clear, location: start),
                .init(color: .black.opacity(0.1), location: start + (end - start) * 0.25),
                .init(color: .black.opacity(0.5), location: start + (end - start) * 0.5),
                .init(color: .black.opacity(0.9), location: start + (end - start) * 0.75),
                .init(color: .black, location: end),
            ],
            startPoint: .top, endPoint: .bottom)
    }
}

/// The shade over a picture's foot. Eased where the picture melts into the
/// page: a straight one shows a line where it starts.
struct FootShade: View {
    let color: Color
    var melts = false

    var body: some View {
        let stops: [(amount: Double, place: CGFloat)] = melts
            ? [(0, 0), (0.03, 0.25), (0.15, 0.45), (0.45, 0.65), (0.83, 0.83), (0.97, 0.94), (1, 1)]
            : [(0, 0), (1, 1)]
        LinearGradient(
            stops: stops.map { .init(color: color.opacity($0.amount), location: $0.place) },
            startPoint: .top, endPoint: .bottom)
    }
}

extension View {
    /// Drawn once into a picture on iPhone, where a live blur is worked out
    /// again at every image of a scroll.
    @ViewBuilder
    func flattened() -> some View {
        #if os(iOS)
        drawingGroup()
        #else
        self
        #endif
    }
}

/// A note without a picture, as a page: its title, the start of its text
/// or its checklist, then its base and date at the foot. As tall as what
/// it holds, or as the wall makes it, unless it is cut to a card's height.
/// Smaller type on iPhone.
struct WallPageArt<Meta: View>: View {
    let item: BaseItem
    let prefs: HomePrefs
    let isCompact: Bool
    /// Whether its text stops where the card does.
    var isCut = false
    @ViewBuilder let meta: Meta

    var body: some View {
        let rows = prefs.showsExcerpt ? WallChecklist.rows(item.excerpt) : nil
        let isEmpty = rows == nil && (!prefs.showsExcerpt || item.plainExcerpt.isEmpty)
        let textSize: CGFloat = isCompact ? 13 : 14
        VStack(alignment: .leading, spacing: isCompact ? 6 : 8) {
            // The title stays when nothing else would show.
            if prefs.showsTitle || isEmpty {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(item.title)
                        .font(.system(size: isCompact ? 15 : 16, weight: .semibold))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    // A note locked on its own, open for now, says so.
                    KindMark(item: item)
                }
            }
            if let rows {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(Array(rows.prefix(isCut ? 4 : 10).enumerated()), id: \.offset) { _, row in
                        HStack(spacing: 8) {
                            Image(systemName: row.done ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(Theme.tertiaryText)
                            Text(row.text)
                                .strikethrough(row.done)
                                .lineLimit(1)
                        }
                    }
                }
                .font(.system(size: textSize))
                .foregroundStyle(Theme.secondaryText)
            } else if !isEmpty {
                Text(item.plainExcerpt)
                    .font(.system(size: textSize))
                    .lineSpacing(3)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(isCompact ? 6 : 8)
                    .fixedSize(horizontal: false, vertical: !isCut)
            }
            Spacer(minLength: 0)
            meta
                .padding(.top, isEmpty ? 2 : 6)
                .foregroundStyle(Theme.tertiaryText)
        }
        .padding(isCompact ? 12 : 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Theme.card)
    }
}

/// A note's base, its icon and name, on the left, and its date on the
/// right, as Home's settings show them.
struct WallMetaArt<Icon: View>: View {
    let item: BaseItem
    let prefs: HomePrefs
    let baseName: String?
    let size: CGFloat
    @ViewBuilder let icon: Icon

    var body: some View {
        if prefs.showsBase || prefs.showsDate {
            HStack(spacing: 5) {
                if prefs.showsBase, let baseName {
                    icon
                    Text(baseName).lineLimit(1)
                }
                Spacer(minLength: 8)
                if prefs.showsDate {
                    // When it changed or was made, as the wall is sorted.
                    Text(homeDate(prefs.sort == .created ? item.created : item.modified))
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .font(.system(size: size, weight: .medium))
        }
    }
}
