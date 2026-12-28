import SwiftUI
import VaultKit

/// How hard the model in use thinks: the level's name, then a slider with a
/// dot for each. The name changes as the knob passes a dot, its letters
/// going the way of the hand. Auto until the person picks one, when the
/// model doesn't say its own; a click on the name goes back to that.
struct EffortSlider: View {
    let model: ChatModelRef
    let info: ChatModelInfo
    /// Where the knob is held, from 0 to 1; nil at rest on a dot.
    @State private var held: Double?

    #if os(macOS)
    private static let knob = CGSize(width: 26, height: 17)
    private static let track: CGFloat = 5
    private static let height: CGFloat = 36
    #else
    private static let knob = CGSize(width: 34, height: 22)
    private static let track: CGFloat = 6
    private static let height = GlassRows.rowHeight
    #endif

    var body: some View {
        let settings = AISettings.shared
        let picked = settings.effort(of: model)
        let shown = picked ?? info.defaultEffort
        let last = Double(info.efforts.count - 1)
        // Auto rests on Medium, dimmed: the model's own isn't known.
        let index = info.efforts.firstIndex(of: shown ?? "medium") ?? info.efforts.count / 2
        let title = shown.map(ModelPicker.title(ofEffort:)) ?? Self.auto
        HStack(spacing: 12) {
            ZStack(alignment: .leading) {
                // As wide as the widest: the slider stays where it is.
                ForEach([Self.auto] + info.efforts.map(ModelPicker.title(ofEffort:)), id: \.self) { Text($0).lineLimit(1).hidden() }
                RollingWord(text: title, order: index)
                    .foregroundStyle(shown == nil ? Theme.secondaryText : Color.primary)
            }
            .fixedSize()
            .contentShape(.rect)
            .onTapGesture { withAnimation(Theme.motion) { settings.setEffort(nil, of: model) } }
            .help(picked == nil ? "" : String(localized: "Let \(info.name) Choose"))
            GeometryReader { proxy in
                slider(value: held ?? Double(index) / last, width: proxy.size.width, isSet: shown != nil)
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { drag in
                            let place = Self.place(drag.location.x, in: proxy.size.width)
                            // A click slides there; a drag is under the hand.
                            withAnimation(drag.translation == .zero ? Theme.motion : nil) { held = place }
                            pick(Int((place * last).rounded()), over: shown)
                        }
                        .onEnded { _ in withAnimation(Theme.motion) { held = nil } })
            }
        }
        .font(Theme.chatControl.weight(.medium))
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(height: Self.height)
        .accessibilityElement()
        .accessibilityLabel(String(localized: "Effort"))
        .accessibilityValue(title)
        .accessibilityAdjustableAction { direction in
            pick(index + (direction == .increment ? 1 : -1), over: shown)
        }
        .help(String(localized: "How hard \(info.name) thinks before it answers"))
        // Another model has its own levels: the knob doesn't slide to its.
        .id(model)
    }

    private func slider(value: Double, width: CGFloat, isSet: Bool) -> some View {
        let inset = Self.knob.width / 2
        let x = inset + (width - inset * 2) * value
        let count = info.efforts.count
        return ZStack(alignment: .leading) {
            Capsule()
                .fill(Theme.fill)
                .frame(height: Self.track)
            Capsule()
                .fill(Theme.accent)
                .frame(width: x, height: Self.track)
                .opacity(isSet ? 1 : 0.35)
            ForEach(0..<count, id: \.self) { dot in
                Circle()
                    .fill(Color.primary.opacity(0.3))
                    .frame(width: Self.track, height: Self.track)
                    .offset(x: inset + (width - inset * 2) * Double(dot) / Double(count - 1) - Self.track / 2)
            }
            Capsule()
                .fill(.white)
                // Without it, the knob is lost on a light panel.
                .strokeBorder(.black.opacity(0.1), lineWidth: 0.5)
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
                .frame(width: Self.knob.width, height: Self.knob.height)
                .scaleEffect(held == nil ? 1 : 1.12)
                .offset(x: x - inset)
        }
        .frame(width: width, height: Self.height)
        .contentShape(.rect)
    }

    private func pick(_ index: Int, over shown: String?) {
        guard info.efforts.indices.contains(index), info.efforts[index] != shown else { return }
        AISettings.shared.setEffort(info.efforts[index], of: model)
    }

    private static func place(_ x: CGFloat, in width: CGFloat) -> Double {
        let inset = knob.width / 2
        return min(1, max(0, (x - inset) / max(1, width - inset * 2)))
    }

    private static var auto: String { String(localized: "Auto") }
}

/// A word that gives way to the next letter by letter, each through a blur,
/// up when `order` rises and down when it falls.
private struct RollingWord: View {
    let text: String
    let order: Int
    /// What was shown before, and how many times it changed.
    @State private var change = Change()

    private struct Change {
        var from: String?
        var rises = true
        var count = 0
    }

    var body: some View {
        Roll(from: change.from, to: text, rises: change.rises)
            // Each change is its own, even in the middle of the last one.
            .id(change.count)
            .onChange(of: Word(text: text, order: order)) { old, new in
                guard old.text != new.text else { return }
                change = Change(from: old.text, rises: new.order >= old.order, count: change.count + 1)
            }
    }

    private struct Word: Equatable {
        let text: String
        let order: Int
    }
}

private struct Roll: View {
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    let from: String?
    let to: String
    let rises: Bool
    @State private var time: Double

    init(from: String?, to: String, rises: Bool) {
        self.from = from
        self.to = to
        self.rises = rises
        _time = State(initialValue: from == nil ? LetterRelay.duration : 0)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            if let from {
                Text(from).textRenderer(LetterRelay(time: time, leaves: true, rises: rises))
            }
            Text(to).textRenderer(LetterRelay(time: time, leaves: false, rises: rises))
        }
        .lineLimit(1)
        .fixedSize()
        .onAppear {
            guard time == 0 else { return }
            if reducesMotion {
                time = LetterRelay.duration
            } else {
                withAnimation(.linear(duration: LetterRelay.duration)) { time = LetterRelay.duration }
            }
        }
    }
}

/// Draws a word on its way in or out, each letter a little after the one
/// before it.
private struct LetterRelay: TextRenderer {
    /// Since the change, in seconds.
    var time: Double
    let leaves: Bool
    let rises: Bool

    static let duration = 0.55
    private static let delay = 0.024

    var animatableData: Double {
        get { time }
        set { time = newValue }
    }

    /// For the blur, and the way up and down.
    var displayPadding: EdgeInsets { EdgeInsets(top: 16, leading: 8, bottom: 16, trailing: 8) }

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        var index = 0.0
        for line in layout {
            for run in line {
                for glyph in run {
                    let progress = min(1, max(0, (time - index * Self.delay) / (leaves ? 0.24 : 0.4)))
                    // From 0, at rest, to 1, gone.
                    let away = leaves ? progress * progress * (3 - 2 * progress) : pow(1 - progress, 3)
                    index += 1
                    guard away < 1 else { continue }
                    let center = CGPoint(x: glyph.typographicBounds.rect.midX, y: glyph.typographicBounds.rect.midY)
                    var letter = context
                    letter.opacity = 1 - away
                    if away > 0 {
                        letter.addFilter(.blur(radius: 5 * away))
                        letter.translateBy(x: center.x, y: center.y + 9 * away * (leaves == rises ? -1 : 1))
                        letter.scaleBy(x: 1 - 0.12 * away, y: 1 - 0.12 * away)
                        letter.translateBy(x: -center.x, y: -center.y)
                    }
                    letter.draw(glyph)
                }
            }
        }
    }
}
