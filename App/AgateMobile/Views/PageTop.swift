import SwiftUI

// The top of a page with tabs, a base's or Recent's: Back, its name and its
// buttons on a line, its tabs under it. As the page scrolls, the tabs rise
// to the name's place, in the middle.

/// How far a page's tabs have risen to its name's place, from 0 to 1. Read
/// only by what moves: the page is not drawn again as it scrolls.
@MainActor
@Observable
final class PageTop {
    fileprivate(set) var rise: CGFloat = 0

    /// Between the line's buttons and the tabs' glass.
    fileprivate static let gap: CGFloat = 10
    /// From the tabs' place to the line: the strip's glass is as high as a
    /// button, with 4 points over it.
    static let climb: CGFloat = Theme.buttonSize + gap + 4
    /// A round button of the line, and the space beside it.
    static let buttonRoom: CGFloat = Theme.buttonSize + 8
    /// A `TabStrip` or `TabMenu`: its glass, with 4 points above and below.
    static let stripHeight: CGFloat = Theme.buttonSize + 8

    /// Trailing space needed for `buttons` round buttons, less any extra
    /// inset the tabs already carry past `Theme.barMargin`.
    static func trailingRoom(buttons: Int, inset: CGFloat = Theme.margin) -> CGFloat {
        let room = buttonRoom + CGFloat(max(buttons - 1, 0)) * (Theme.buttonSize + Theme.barSpacing)
        return max(0, room - (inset - Theme.barMargin))
    }

    /// Smoothstep on `0...1`.
    static func ease(_ value: CGFloat) -> CGFloat {
        let x = min(max(value, 0), 1)
        return x * x * (3 - 2 * x)
    }

    /// Narrowing over the first part of a climb, so tabs clear the buttons
    /// before reaching their line.
    static func sideEase(_ rise: CGFloat) -> CGFloat {
        ease(rise / 0.45)
    }

    /// Another tab's notes start at their top, the tabs where they are.
    func startOver(in model: MobileModel, isBoard: Bool = false) async {
        await model.dockFold.startOver(keepsRise: rise > 0.5 && !isBoard) { model.topPage }
        // Told of another page's since, it did not change.
        let new = model.dockFold.rise
        if rise != new { withAnimation(Theme.motion) { rise = new } }
    }
}

/// Back, the page's name and its buttons, where the system's bar would have
/// them: that one keeps every touch in its band from the tabs that rise
/// there, and lingers over the page it goes back to.
struct PageTopLine<Name: View, Buttons: View>: View {
    @Environment(\.dismiss) private var dismiss
    let top: PageTop
    @ViewBuilder let name: Name
    @ViewBuilder let buttons: Buttons

    var body: some View {
        HStack(spacing: Theme.barSpacing) {
            RoundButton(systemImage: "chevron.left", label: String(localized: "Back")) { dismiss() }
            name
                .font(.headline)
                .lineLimit(1)
                .modifier(LeavingName(top: top))
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            buttons
        }
        .padding(.horizontal, Theme.barMargin)
        .dynamicTypeSize(...Theme.controlTypeLimit)
    }
}

/// Follows the page's scroll, while it is the one in front. A board's columns
/// scroll, not the board: its tabs rise at once.
struct PageTopFollower: View {
    @Environment(MobileModel.self) private var model
    @Environment(Router.self) private var router
    let top: PageTop
    let page: Route
    var isBoard = false

    var body: some View {
        let rise = model.dockFold.rise
        Color.clear
            .onChange(of: rise) {
                guard router.path.last == page else { return }
                // All the way at once, it was not by a finger.
                if !isBoard, abs(top.rise - rise) < 1 {
                    top.rise = rise
                } else if rise == 0 || rise == 1 {
                    withAnimation(Theme.motion) { top.rise = rise }
                }
            }
            // Held between the two, it waits for the finger to leave.
            .task(id: rise) {
                guard !isBoard, router.path.last == page else { return }
                while rise > 0, rise < 1 {
                    guard (try? await Task.sleep(for: .milliseconds(120))) != nil, model.dockFold.settleRise() else { return }
                }
            }
    }
}

extension View {
    /// A page's tabs, under its line, with as many buttons on its right.
    func risingTabs(_ top: PageTop, buttons: Int) -> some View {
        padding(.top, PageTop.gap)
            .modifier(RisingTabs(top: top, buttons: buttons))
    }
}

/// The tabs: narrower first, then up between Back and the buttons, which they
/// never pass under.
private struct RisingTabs: ViewModifier {
    let top: PageTop
    let buttons: Int

    func body(content: Content) -> some View {
        let side = PageTop.sideEase(top.rise), up = PageTop.ease((top.rise - 0.2) / 0.8)
        content
            .environment(\.tabsCentering, up)
            .padding(.leading, PageTop.buttonRoom * side)
            .padding(.trailing, PageTop.trailingRoom(buttons: buttons) * side)
            .offset(y: -PageTop.climb * up)
    }
}

/// The name, gone before the tabs are at its place.
private struct LeavingName: ViewModifier {
    let top: PageTop

    func body(content: Content) -> some View {
        content
            .opacity(1 - min(top.rise * 1.8, 1))
            .offset(y: -12 * top.rise)
    }
}
