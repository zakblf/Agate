import SwiftUI

#if os(macOS)
typealias PlatformColor = NSColor
typealias PlatformImage = NSImage
#else
typealias PlatformColor = UIColor
typealias PlatformImage = UIImage
#endif

/// The app's grays, the same on the Mac and the iPhone, as AppKit and UIKit
/// draw them. SwiftUI takes them from `Theme`, which says what each is for.
enum Palette {
    /// A soft gray over the page, darker than it in light mode, lighter in
    /// dark mode: cards, quiet fills, what is under the pointer.
    static let card = gray(light: 0.045, dark: 0.065)
    /// What is pressed, or chosen in a list over glass.
    static let pressed = gray(light: 0.10, dark: 0.14)
    /// The open view and tab on both devices, the lit house of the iPhone's
    /// bar, the chosen row of the Mac's sidebar in light mode, as the
    /// system's own segments: those darken what is behind by 20 of 255, or
    /// lighten it in dark mode, by a private filter.
    static let barChosen = gray(light: 0.08, dark: 0.10)
    /// The lines between the Mac's tabs.
    static let barLine = gray(light: 0.20, dark: 0.27)
    /// Every thin line: a picture's edge, a board's card.
    static let border = gray(light: 0.13, dark: 0.20)
    static let secondaryText = gray(light: 0.58, dark: 0.60)
    static let tertiaryText = gray(light: 0.40, dark: 0.40)
    /// The chosen option of a segmented choice.
    static let chosen = PlatformColor.adaptive(light: .white, dark: PlatformColor(white: 1, alpha: 0.15))
    /// Behind ==highlighted== text in a note: a soft honey, as a marker pen.
    static let highlight = PlatformColor.adaptive(light: .rgb(0xFFCC73, alpha: 0.38), dark: .rgb(0xFFCC73, alpha: 0.32))
    #if os(macOS)
    static let text = NSColor.labelColor
    /// The names in the toolbar and in the sidebar: as black as the system
    /// draws its toolbar's symbols, a step darker than a page's text.
    static let barText = NSColor.textColor
    #else
    static let text = UIColor.label
    #endif

    /// Black in light mode, white in dark mode, at these opacities.
    private static func gray(light: CGFloat, dark: CGFloat) -> PlatformColor {
        .adaptive(light: PlatformColor(white: 0, alpha: light), dark: PlatformColor(white: 1, alpha: dark))
    }
}

extension PlatformColor {
    /// 0xRRGGBB, in sRGB.
    static func rgb(_ hex: UInt32, alpha: CGFloat = 1) -> PlatformColor {
        let red = CGFloat(hex >> 16 & 0xFF) / 255, green = CGFloat(hex >> 8 & 0xFF) / 255, blue = CGFloat(hex & 0xFF) / 255
        #if os(macOS)
        return NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
        #else
        return UIColor(red: red, green: green, blue: blue, alpha: alpha)
        #endif
    }

    /// One color in light mode, another in dark mode.
    static func adaptive(light: PlatformColor, dark: PlatformColor) -> PlatformColor {
        adaptive { isDark in isDark ? dark : light }
    }

    /// A color asked for each time it is drawn, in light or dark mode.
    static func adaptive(_ color: @escaping @Sendable (_ isDark: Bool) -> PlatformColor) -> PlatformColor {
        #if os(macOS)
        NSColor(name: nil) { color($0.isDark) }
        #else
        UIColor { color($0.userInterfaceStyle == .dark) }
        #endif
    }
}

extension Color {
    init(platform color: PlatformColor) {
        #if os(macOS)
        self.init(nsColor: color)
        #else
        self.init(uiColor: color)
        #endif
    }
}

extension Image {
    init(platform image: PlatformImage) {
        #if os(macOS)
        self.init(nsImage: image)
        #else
        self.init(uiImage: image)
        #endif
    }
}

#if os(macOS)
extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.aqua, .darkAqua]) == .darkAqua }
}
#endif
