import AppKit
import QuartzCore

// The cards of the Cards, Board and List views move as Home's do, on
// Home's own springs: under the pointer a card grows a little; as a
// view shows, its cards arrive in turn, each from a
// little lower; when the notes are sorted, filtered or laid out again,
// each card glides from where it was, and a new one fades in. Each card
// is a view of its own, on its own layer, so it moves without its page
// being drawn again. Nothing moves with Reduce Motion on.

@MainActor
enum CardMotion {
    /// A spring as SwiftUI's `.spring(response:dampingFraction:)`.
    struct Spring {
        let response: Double
        let damping: Double
    }

    static var reducesMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// Slower motion for a debug run that films it (`MotionMode`).
    static var slowdown: Double = 1

    /// Home's cards under the pointer: `Theme.motion`.
    static let hover = Spring(response: Theme.motionResponse, damping: Theme.motionDamping)
    /// Home's cards arriving, and a card let go: `Theme.settle`.
    static let settle = Spring(response: Theme.settleResponse, damping: Theme.settleDamping)
    /// Home's wall as its notes change: `Theme.motion`.
    static let glide = Spring(response: Theme.motionResponse, damping: Theme.motionDamping)
    /// The note panel beside the cards, at their pace, and never past its
    /// place: it would leave a gap at the window's edge.
    static let panel = Spring(response: Theme.motionResponse, damping: 1)
    /// Home's cards arrive from this much lower, each this long after the
    /// one before, the first after `arrivalDelay`, up to `arrivalSteps`.
    static let arrivalRise: CGFloat = 14
    static let arrivalDelay = 0.04
    static let arrivalStep = 0.055
    static let arrivalSteps = 16

    static func spring(_ keyPath: String, _ spring: Spring) -> CASpringAnimation {
        let response = spring.response * slowdown
        let animation = CASpringAnimation(keyPath: keyPath)
        animation.mass = 1
        animation.stiffness = pow(2 * .pi / response, 2)
        animation.damping = 4 * .pi * spring.damping / response
        animation.duration = animation.settlingDuration
        return animation
    }

    /// Where cards are in their window, by note, to glide from.
    static func places(of cards: [CardView]) -> [String: NSRect] {
        Dictionary(cards.map { ($0.id, $0.convert($0.bounds, to: nil)) }, uniquingKeysWith: { first, _ in first })
    }

    /// How long after the cards before it a card arrives, by its turn.
    static func turnDelay(_ turn: Int) -> Double {
        arrivalDelay + Double(min(turn, arrivalSteps)) * arrivalStep
    }
}

/// A page whose cards move as Home's.
@MainActor
protocol CardsPage: AnyObject {
    /// Its cards arrive in turn, as it shows, once it has them.
    func enterCards()
}

/// What a page's cards are to do once the page has laid them out: glide
/// from where they were, or arrive in turn. The page asks before it
/// changes, then gives its cards on screen each time it is laid out, so
/// each card moves from its own row as the row is laid out, and a card
/// shown a moment later, as a column laid out after the others, joins in.
@MainActor
final class CardMoves {
    /// How long after the page asked, cards shown still glide or arrive.
    private static let glideWindow: CFTimeInterval = 0.3
    private static let arrivalWindow: CFTimeInterval = 1.5
    private static let joinWindow: CFTimeInterval = 0.5

    private var before: [String: NSRect] = [:]
    private var farthest: CGFloat = .infinity
    private var glideAsked: CFTimeInterval = -.infinity
    private var arrivalAsked: CFTimeInterval?
    private var arrivalStarted: CFTimeInterval = -.infinity
    /// The cards that moved already, this time.
    private var moved: Set<String> = []
    /// Where each card that glides was when it set off: laid out again
    /// at another place, as the page is laid out twice, it sets off again.
    private var setOff: [String: NSRect] = [:]
    private var turns = 0

    /// The cards will glide from where these are now; one that was not
    /// among them, or comes from farther than `farthest` across, fades in.
    func glide(from cards: [CardView], farthest: CGFloat = .infinity) {
        guard !CardMotion.reducesMotion, !cards.isEmpty else { return }
        before = CardMotion.places(of: cards)
        self.farthest = farthest
        glideAsked = CACurrentMediaTime()
        moved = []
        setOff = [:]
    }

    /// The cards will arrive in turn, as the page shows.
    func arrive() {
        guard !CardMotion.reducesMotion else { return }
        arrivalAsked = CACurrentMediaTime()
        moved = []
        turns = 0
    }

    /// Whether cards are still to move, so the page gives them.
    var isPending: Bool {
        let now = CACurrentMediaTime()
        return arrivalAsked != nil || now - arrivalStarted < Self.joinWindow || now - glideAsked < Self.glideWindow
    }

    /// The page laid out these cards, on screen: each that has not moved
    /// yet moves as asked.
    func apply(to cards: [CardView]) {
        let now = CACurrentMediaTime()
        if let asked = arrivalAsked {
            if now - asked > Self.arrivalWindow {
                arrivalAsked = nil
            } else if !cards.isEmpty {
                arrivalAsked = nil
                arrivalStarted = now
            }
        }
        if now - arrivalStarted >= Self.joinWindow, now - glideAsked < Self.glideWindow {
            glide(cards)
            return
        }
        guard now - arrivalStarted < Self.joinWindow else { return }
        // In turn, by line then from left to right, after any that arrive
        // already.
        let elapsed = (now - arrivalStarted) / CardMotion.slowdown
        let waiting = cards.filter { !moved.contains($0.id) }
        let placed: [(card: CardView, frame: NSRect)] = waiting.map { ($0, $0.convert($0.bounds, to: nil)) }
        // In the window, from its bottom: the top line first.
        let ordered = placed.sorted { (a: (card: CardView, frame: NSRect), b: (card: CardView, frame: NSRect)) -> Bool in
            let rise = a.frame.maxY - b.frame.maxY
            return abs(rise) > 4 ? rise > 0 : a.frame.minX < b.frame.minX
        }
        for (card, _) in ordered {
            moved.insert(card.id)
            card.arrive(after: max(0, CardMotion.turnDelay(turns) - elapsed))
            turns += 1
        }
    }

    /// Each card glides from where it was, from its middle;
    /// one that was not on screen, or comes from too far across, fades in.
    private func glide(_ cards: [CardView]) {
        for card in cards {
            let place = card.convert(card.bounds, to: nil)
            if moved.contains(card.id) {
                // Laid out again at another place: it sets off again from
                // where it was, unless its glide is under way, which goes
                // on from where it is drawn (`CardView.show`).
                guard let start = setOff[card.id], !start.equalTo(place), !card.isMoving else {
                    if setOff[card.id] != nil { setOff[card.id] = place }
                    continue
                }
            }
            moved.insert(card.id)
            guard let old = before[card.id], abs(old.minX - place.minX) <= farthest else {
                card.fadeIn()
                continue
            }
            setOff[card.id] = place
            // From its old middle and its old width. The window's points go
            // up; the card's offset, down.
            let offset = CGSize(width: old.midX - place.midX, height: place.midY - old.midY)
            let size = place.width > 0 ? old.width / place.width : 1
            if abs(offset.width) > 0.5 || abs(offset.height) > 0.5 || abs(size - 1) > 0.005 { card.glide(from: offset, size: size) }
        }
    }
}

/// A note's card on a page. Its page places it and draws it, and says
/// whether it is under the pointer or pressed; it moves on its own,
/// growing about its middle. No shadow, as on Home.
final class CardView: NSView {
    /// The note it shows.
    private(set) var id = ""
    /// How much it grows under the pointer.
    var hoverScale: CGFloat = 1.03
    /// What its page draws.
    let face = CardFace()
    private(set) var isLifted = false
    private(set) var isPressed = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        face.frame = bounds
        face.autoresizingMask = [.width, .height]
        addSubview(face)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shows a note's card at `frame`; another note's, it is at rest.
    func show(_ id: String, frame: NSRect, isLifted lifted: Bool) {
        if id != self.id {
            self.id = id
            layer?.removeAllAnimations()
            isPressed = false
            if isLifted {
                isLifted = false
                raise(false)
            }
        }
        if !self.frame.equalTo(frame) {
            // Moved again while it glides, as the page is laid out twice:
            // it glides on from where it is drawn now.
            let shown = isMoving ? shownFrame : nil
            self.frame = frame
            if let shown {
                glide(
                    from: CGSize(width: shown.midX - frame.midX, height: shown.midY - frame.midY),
                    size: frame.width > 0 ? shown.width / frame.width : 1)
            }
        }
        face.needsDisplay = true
        setLifted(lifted, animated: false)
    }

    override func setFrameSize(_ newSize: NSSize) {
        let resized = newSize != frame.size
        super.setFrameSize(newSize)
        guard resized else { return }
        // A card grown or pressed stays so about its new middle.
        if scale != 1 { hold() }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        face.needsDisplay = true
    }

    // MARK: State

    /// Under the pointer, it grows on Home's spring.
    func setLifted(_ lifted: Bool, animated: Bool = true) {
        guard lifted != isLifted else { return }
        isLifted = lifted
        raise(lifted)
        let animated = animated && window != nil && !CardMotion.reducesMotion
        if animated { move(on: CardMotion.hover) } else { hold() }
    }

    /// Under a click it gives a little, as Home's cards do, and comes back
    /// when let go.
    func setPressed(_ pressed: Bool, animated: Bool = true) {
        guard pressed != isPressed else { return }
        isPressed = pressed
        guard animated, window != nil, !CardMotion.reducesMotion, let layer else {
            hold()
            return
        }
        if pressed {
            let give = CABasicAnimation(keyPath: "transform")
            give.fromValue = NSValue(caTransform3D: layer.presentation()?.transform ?? layer.transform)
            give.toValue = NSValue(caTransform3D: transform(scale: scale))
            give.duration = Theme.quickDuration * CardMotion.slowdown
            give.timingFunction = CAMediaTimingFunction(name: .easeOut)
            keep(give, on: layer)
        } else {
            move(on: CardMotion.settle)
        }
    }

    /// Under the pointer, its row is over the others, so the grown card
    /// covers the ones next to it, as on Home.
    private func raise(_ raised: Bool) {
        var view = superview
        while let current = view, !(current is NSTableRowView) { view = current.superview }
        view?.layer?.zPosition = raised ? 1 : 0
    }

    // MARK: Motion

    /// Arrives from a little lower, faded, `delay` from now.
    func arrive(after delay: Double) {
        guard let layer else { return }
        let start = CACurrentMediaTime() + delay * CardMotion.slowdown
        let rise = CardMotion.spring("transform", CardMotion.settle)
        rise.fromValue = NSValue(caTransform3D: transform(scale: scale, offset: CGSize(width: 0, height: CardMotion.arrivalRise)))
        rise.toValue = NSValue(caTransform3D: transform(scale: scale))
        rise.beginTime = start
        rise.fillMode = .both
        rise.isRemovedOnCompletion = false
        layer.add(rise, forKey: "motion")
        let fade = CardMotion.spring("opacity", CardMotion.settle)
        fade.fromValue = 0
        fade.toValue = 1
        fade.beginTime = start
        fade.fillMode = .backwards
        layer.add(fade, forKey: "fade")
    }

    /// Glides to its place from `offset` away, its middle right and down,
    /// and from `size` times its own.
    func glide(from offset: CGSize, size: CGFloat) {
        guard let layer else { return }
        let move = CardMotion.spring("transform", CardMotion.glide)
        move.fromValue = NSValue(caTransform3D: transform(scale: scale * size, offset: offset))
        move.toValue = NSValue(caTransform3D: transform(scale: scale))
        keep(move, on: layer)
    }

    /// A card new to the page fades in where it lands.
    func fadeIn() {
        guard let layer else { return }
        let fade = CardMotion.spring("opacity", CardMotion.glide)
        fade.fromValue = 0
        fade.toValue = 1
        layer.add(fade, forKey: "fade")
    }

    /// Whether it glides or arrives now, its motion under way: one just
    /// asked for, its page sets off again.
    var isMoving: Bool {
        guard let motion = layer?.animation(forKey: "motion"), motion.beginTime > 0 else { return false }
        return motion.beginTime + motion.duration > CACurrentMediaTime()
    }

    /// Where it is drawn now, in its superview, as it moves.
    private var shownFrame: NSRect? {
        guard let layer, let shown = layer.presentation()?.transform else { return nil }
        let anchor = layer.anchorPoint
        let size = layer.bounds.size
        let pivot = CGPoint(x: (0.5 - anchor.x) * size.width, y: (0.5 - anchor.y) * size.height)
        let down: CGFloat = superview?.isFlipped == false ? -1 : 1
        let grown = shown.m11
        let offset = CGPoint(x: shown.m41 - pivot.x * (1 - grown), y: (shown.m42 - pivot.y * (1 - grown)) * down)
        let width = frame.width * grown
        let height = frame.height * grown
        return NSRect(x: frame.midX + offset.x - width / 2, y: frame.midY + offset.y - height / 2, width: width, height: height)
    }

    private var scale: CGFloat {
        isPressed ? Theme.pressScale : isLifted && !CardMotion.reducesMotion ? hoverScale : 1
    }

    /// From where it is drawn now to its scale, on a spring.
    private func move(on spring: CardMotion.Spring) {
        guard let layer else { return }
        let move = CardMotion.spring("transform", spring)
        move.fromValue = NSValue(caTransform3D: layer.presentation()?.transform ?? layer.transform)
        move.toValue = NSValue(caTransform3D: transform(scale: scale))
        keep(move, on: layer)
    }

    /// At its scale now. AppKit owns the layer's own transform, so the
    /// card's is an animation that stays.
    private func hold() {
        guard let layer else { return }
        let still = CABasicAnimation(keyPath: "transform")
        let value = NSValue(caTransform3D: transform(scale: scale))
        still.fromValue = value
        still.toValue = value
        still.duration = 0.001
        keep(still, on: layer)
    }

    private func keep(_ animation: CAAnimation, on layer: CALayer) {
        animation.fillMode = .forwards
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: "motion")
    }

    /// The card grown by `scale` about its middle, and moved by `offset`,
    /// right and down.
    private func transform(scale: CGFloat, offset: CGSize = .zero) -> CATransform3D {
        guard let layer else { return CATransform3DIdentity }
        let anchor = layer.anchorPoint
        let size = layer.bounds.size
        let pivot = CGPoint(x: (0.5 - anchor.x) * size.width, y: (0.5 - anchor.y) * size.height)
        // A flipped view's layer goes down, as the view does, in the
        // window or not yet.
        let down: CGFloat = superview?.isFlipped == false ? -1 : 1
        let moved = CATransform3DMakeTranslation(pivot.x + offset.width, pivot.y + offset.height * down, 0)
        return CATransform3DTranslate(CATransform3DScale(moved, scale, scale, 1), -pivot.x, -pivot.y, 0)
    }
}

/// What a card shows, drawn by its page in its bounds.
final class CardFace: NSView, DrawsLinks {
    let links = LinkTargets()
    /// Draws the card in the rect it is given.
    var drawing: ((NSRect, CardFace) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        let resized = newSize != frame.size
        super.setFrameSize(newSize)
        if resized { needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        links.removeAll()
        drawing?(bounds, self)
    }
}
