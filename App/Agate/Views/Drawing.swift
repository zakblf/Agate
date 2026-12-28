import SwiftUI

// Small drawing helpers for what the system does not draw itself: the
// hover backgrounds.

extension View {
    /// A soft background while the pointer is over the view, from `leading`.
    func hoverHighlight(leading: CGFloat = 0) -> some View {
        modifier(HoverHighlight(leading: leading))
    }
}

private struct HoverHighlight: ViewModifier {
    let leading: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                Theme.rowShape
                    .fill(isHovered ? Theme.hover : .clear)
                    .padding(.leading, leading)
            }
            .onHover { isHovered = $0 }
    }
}
