import SwiftUI

// Small drawing helpers for what the system does not draw itself: the
// hover backgrounds.

extension View {
    /// A soft background while the pointer is over the view.
    func hoverHighlight(cornerRadius: CGFloat = Theme.rowRadius) -> some View {
        modifier(HoverHighlight(cornerRadius: cornerRadius))
    }
}

private struct HoverHighlight: ViewModifier {
    let cornerRadius: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background(isHovered ? Theme.hover : .clear, in: .rect(cornerRadius: cornerRadius, style: .continuous))
            .onHover { isHovered = $0 }
    }
}
