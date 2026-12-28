import SwiftUI

/// The header at the top of its host, never centered in it: while the
/// host is still at its old height, the header's top stays put.
struct TopPinned<Content: View>: View {
    let content: Content

    var body: some View {
        TopPinnedLayout { content }
    }
}

private struct TopPinnedLayout: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let fitted = subviews.first?.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil)) ?? .zero
        // Measured with no height to fit: its own. Given its host's
        // height: all of it, so the host does not center it.
        guard let height = proposal.height, height < 100_000 else { return fitted }
        return CGSize(width: proposal.width ?? fitted.width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin, anchor: .topLeading, proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
}
