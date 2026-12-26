import SwiftUI
import VaultKit

// The Mac's wall of recent notes: how they are laid in columns, and how a
// picture is drawn on it. A page of text is `WallPageArt`, in App/Shared.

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
/// words of a card.
struct BlurredFoot<Picture: View>: View {
    let picture: Picture
    /// The size of the whole picture.
    let size: CGSize
    /// How tall the band is.
    let band: CGFloat
    let shade: Color

    /// Each blur, and where in the band it comes in and is whole.
    private let blurs: [(radius: CGFloat, from: CGFloat, to: CGFloat)] = [(2, 0, 0.35), (8, 0.25, 0.65), (16, 0.55, 1)]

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
            LinearGradient(colors: [shade.opacity(0), shade], startPoint: .top, endPoint: .bottom)
                .frame(height: band)
        }
        .frame(height: band, alignment: .bottom)
        .clipped()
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
