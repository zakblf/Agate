import SwiftUI

/// Lays its views out left to right, onto the next line when one no
/// longer fits, each line centered on its tallest view: Home's favorite
/// bases, as pills.
struct FlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat
    /// Of a line, whatever the room; by default, all of the room.
    var width: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let lines = lines(for: width ?? proposal.width ?? .infinity, subviews: subviews)
        let width = lines.map(\.width).max() ?? 0
        let height = lines.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(lines.count - 1, 0))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for line in lines(for: width ?? bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in line.indices {
                let size = fitted(subviews[index], in: width ?? bounds.width)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (line.height - size.height) / 2),
                    proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += line.height + lineSpacing
        }
    }

    /// A line: its views, width and height.
    private struct Line {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    /// A view at its own size, never wider than a line.
    private func fitted(_ subview: LayoutSubview, in maxWidth: CGFloat) -> CGSize {
        let size = subview.sizeThatFits(.unspecified)
        guard size.width > maxWidth, maxWidth.isFinite else { return size }
        return subview.sizeThatFits(ProposedViewSize(width: maxWidth, height: nil))
    }

    private func lines(for maxWidth: CGFloat, subviews: Subviews) -> [Line] {
        var lines: [Line] = [Line()]
        for index in subviews.indices {
            let size = fitted(subviews[index], in: maxWidth)
            var line = lines[lines.count - 1]
            if !line.indices.isEmpty, line.width + spacing + size.width > maxWidth {
                lines.append(Line())
                line = Line()
            }
            line.width = line.indices.isEmpty ? size.width : line.width + spacing + size.width
            line.height = max(line.height, size.height)
            line.indices.append(index)
            lines[lines.count - 1] = line
        }
        return lines
    }
}
