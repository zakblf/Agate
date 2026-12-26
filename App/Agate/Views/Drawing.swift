import SwiftUI

// Small drawing helpers for what the system does not draw itself: the
// hover backgrounds.

extension View {
    /// A soft background while the pointer is over the view, from `leading`.
    func hoverHighlight(cornerRadius: CGFloat = Theme.rowRadius, leading: CGFloat = 0) -> some View {
        modifier(HoverHighlight(cornerRadius: cornerRadius, leading: leading))
    }
}

private struct HoverHighlight: ViewModifier {
    let cornerRadius: CGFloat
    let leading: CGFloat
    @State private var isHovered = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(isHovered ? Theme.hover : .clear)
                    .padding(.leading, leading)
            }
            .onHover { isHovered = $0 }
    }
}
