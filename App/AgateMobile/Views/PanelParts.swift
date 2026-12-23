import SwiftUI
import VaultKit

// The lines of the Options panel: the Mac's, sized for a finger.

enum PanelLook {
    static let width: CGFloat = 330
    static let lineHeight = GlassRows.rowHeight
    static let font = GlassRows.font
    static let radius = GlassRows.radius
    /// A line's highlight from the panel's edge, its corners concentric
    /// with it.
    static let inset: CGFloat = 6
    /// A line's words from its highlight's edge.
    static let textInset: CGFloat = 10
    static let symbolWidth: CGFloat = 24
    static let lineShape = RoundedRectangle(cornerRadius: radius - inset, style: .continuous)
}

extension View {
    /// Aligned with the words of the lines.
    func panelMargins() -> some View {
        padding(.horizontal, PanelLook.inset + PanelLook.textInset)
    }
}

/// A gray symbol, the title, then whatever goes on the right.
struct PanelLine<Icon: View, Trailing: View>: View {
    let title: String
    var isDestructive = false
    @ViewBuilder let icon: Icon
    @ViewBuilder let trailing: Trailing

    var body: some View {
        HStack(spacing: 10) {
            if Icon.self != EmptyView.self {
                icon
                    .foregroundStyle(isDestructive ? Color.red : Theme.secondaryText)
                    .frame(width: PanelLook.symbolWidth)
            }
            Text(title)
                .foregroundStyle(isDestructive ? Color.red : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
                .layoutPriority(1)
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, PanelLook.textInset)
        .frame(maxWidth: .infinity, minHeight: PanelLook.lineHeight, alignment: .leading)
        .contentShape(.rect)
    }
}

extension PanelLine where Icon == Image {
    init(symbol: String, title: String, isDestructive: Bool = false, @ViewBuilder trailing: () -> Trailing) {
        self.init(title: title, isDestructive: isDestructive, icon: { Image(systemName: symbol) }, trailing: trailing)
    }
}

/// On the right of a line: its value in gray, and a chevron when the line
/// opens a page.
struct PanelValue: View {
    var value: String?
    var opensPage = true

    var body: some View {
        HStack(spacing: 5) {
            if let value {
                Text(value)
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            if opensPage {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.tertiaryText)
                    .accessibilityHidden(true)
            }
        }
    }
}

extension EnvironmentValues {
    /// Whether the line is held to be moved: off, not dimmed.
    @Entry var isPanelLineHeld = false
}

/// A line pressed takes the gray the Mac's takes under the pointer.
struct PanelButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        PanelButton(configuration: configuration)
    }
}

private struct PanelButton: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isPanelLineHeld) private var isHeld

    var body: some View {
        configuration.label
            .background(configuration.isPressed ? Theme.fill : .clear, in: PanelLook.lineShape)
            .opacity(isEnabled || isHeld ? 1 : 0.4)
            .padding(.horizontal, PanelLook.inset)
    }
}

/// A line that opens a page.
struct PanelPageLine: View {
    @Environment(MobileModel.self) private var model
    let symbol: String
    let title: String
    var value: String?
    let page: OptionsPage

    var body: some View {
        Button {
            model.options.push(page)
        } label: {
            PanelLine(symbol: symbol, title: title) { PanelValue(value: value) }
        }
        .buttonStyle(PanelButtonStyle())
    }
}

/// A line that does something at once.
struct PanelActionLine: View {
    let symbol: String
    let title: String
    var isDestructive = false
    let action: () -> Void

    var body: some View {
        Button(role: isDestructive ? .destructive : nil, action: action) {
            PanelLine(symbol: symbol, title: title, isDestructive: isDestructive) { EmptyView() }
        }
        .buttonStyle(PanelButtonStyle())
    }
}

struct PanelToggleLine: View {
    let symbol: String
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        PanelLine(symbol: symbol, title: title) {
            Toggle(title, isOn: $isOn)
                .labelsHidden()
        }
        .padding(.horizontal, PanelLook.inset)
        .accessibilityElement(children: .ignore)
        .accessibilityRepresentation { Toggle(title, isOn: $isOn) }
    }
}

/// A line whose choices are side by side on its right.
struct PanelPickerLine<Value: Hashable>: View {
    let symbol: String
    let title: String
    let options: [Value]
    @Binding var selection: Value
    let name: (Value) -> String

    var body: some View {
        PanelLine(symbol: symbol, title: title) {
            CapsulePicker(options, selection: $selection, title: name)
                .fixedSize()
        }
        .padding(.horizontal, PanelLook.inset)
    }
}

/// A choice among others, checked on the right when it is the one made,
/// with what it looks like under it if need be.
struct PanelCheckLine: View {
    let title: String
    var detail: String?
    var symbol: String?
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let symbol {
                    Image(systemName: symbol)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: PanelLook.symbolWidth)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .foregroundStyle(Color.primary)
                        .lineLimit(1)
                    if let detail {
                        Text(detail)
                            .font(Theme.small)
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(2)
                            .multilineTextAlignment(.leading)
                    }
                }
                Spacer(minLength: 8)
                if isOn {
                    Image(systemName: "checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                }
            }
            .padding(.horizontal, PanelLook.textInset)
            .padding(.vertical, detail == nil ? 0 : 7)
            .frame(maxWidth: .infinity, minHeight: PanelLook.lineHeight, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(PanelButtonStyle())
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// The page's top: back on the left, then its name.
struct PanelBackHeader: View {
    let title: String
    let goBack: () -> Void

    var body: some View {
        Button(action: goBack) {
            HStack(spacing: 8) {
                Image(systemName: "chevron.left")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.secondaryText)
                Text(title)
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.primary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, PanelLook.textInset)
            .frame(height: PanelLook.lineHeight)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, PanelLook.inset)
        .accessibilityLabel("Back")
        .accessibilityValue(title)
    }
}

/// A view's or a base's icon and name on a line, without a box: the icon
/// opens the icons, the name is typed in where it is.
struct PanelNameLine<Icon: View>: View {
    let name: String
    let placeholder: String
    /// Given a new name only.
    let save: (String) -> Void
    let openIcons: () -> Void
    @ViewBuilder let icon: Icon
    @State private var typed = ""
    /// The name given last, before the base or the view has it.
    @State private var saved = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Button(action: openIcons) {
                icon
                    .frame(width: PanelLook.symbolWidth, height: PanelLook.lineHeight)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Icon")
            TextField(placeholder, text: $typed)
                .fontWeight(.semibold)
                .submitLabel(.done)
                .focused($isFocused)
                .onSubmit(commit)
        }
        .padding(.horizontal, PanelLook.inset + PanelLook.textInset)
        .frame(minHeight: PanelLook.lineHeight)
        .onChange(of: name, initial: true) { _, name in
            saved = name
            if !isFocused { typed = name }
        }
        .onChange(of: isFocused) { _, isFocused in
            if !isFocused { commit() }
        }
        .onDisappear(perform: commit)
    }

    private func commit() {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            typed = saved
            return
        }
        guard trimmed != saved else { return }
        saved = trimmed
        save(trimmed)
    }
}

/// A line to name something new in place: its + and its title until it is
/// tapped, then the field.
struct PanelNewLine: View {
    let title: String
    let placeholder: String
    let add: (String) -> Void
    @State private var isAdding = false
    @State private var name = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        if isAdding {
            PanelTypeLine(placeholder: placeholder, text: $name, submit: submit)
                .focused($isFocused)
                .onAppear { isFocused = true }
                .onChange(of: isFocused) { _, isFocused in
                    if !isFocused { isAdding = false }
                }
        } else {
            PanelActionLine(symbol: "plus", title: title) {
                name = ""
                isAdding = true
            }
        }
    }

    private func submit() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        isAdding = false
        if !name.isEmpty { add(name) }
    }
}

/// A + and a field, as a line.
struct PanelTypeLine: View {
    let placeholder: String
    @Binding var text: String
    let submit: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus")
                .foregroundStyle(Theme.secondaryText)
                .frame(width: PanelLook.symbolWidth)
            TextField(placeholder, text: $text)
                .submitLabel(.done)
                .onSubmit(submit)
        }
        .panelMargins()
        .frame(minHeight: PanelLook.lineHeight)
    }
}

/// A hairline between two groups of lines.
struct PanelDivider: View {
    var body: some View {
        Rectangle()
            .fill(Theme.border)
            .frame(height: 1)
            .padding(.vertical, 6)
            .panelMargins()
    }
}

/// A small title over a group of lines.
struct PanelSection: View {
    let title: String

    var body: some View {
        SectionTitle(title)
            .padding(.top, 10)
            .padding(.bottom, 4)
            .panelMargins()
    }
}

/// A line of explanation.
struct PanelHint: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.small)
            .foregroundStyle(Theme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
            .panelMargins()
    }
}

/// A choice drawn small on the page's color, its name under it: outlined
/// in the accent once chosen.
struct PanelTile<Preview: View>: View {
    let title: String
    let isOn: Bool
    let pick: () -> Void
    @ViewBuilder let preview: Preview

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 6) {
                preview
                    .frame(maxWidth: .infinity)
                    .frame(height: 58)
                    .background(Theme.page, in: .rect(cornerRadius: Theme.smallRadius, style: .continuous))
                Text(title)
                    .font(Theme.small.weight(.medium))
                    .foregroundStyle(isOn ? Color.primary : Theme.secondaryText)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .padding(6)
            .cardBackground()
            .choiceOutline(isOn)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

// MARK: Holding a line

/// Lines that move by holding one, then dragging it up or down, as the
/// Mac's under the pointer.
struct PanelReorderList<Item: Identifiable, Line: View>: View where Item.ID == String {
    let items: [Item]
    /// The items' ids in their new order.
    let move: ([String]) -> Void
    @ViewBuilder let line: (Item) -> Line
    @State private var drag = PanelReorder()
    /// How tall a line is, as laid out, whatever the text's size.
    @State private var step = PanelLook.lineHeight

    var body: some View {
        let shown = drag.id == nil ? items : drag.order.compactMap { id in items.first { $0.id == id } }
        ForEach(shown) { item in
            let isDragged = drag.id == item.id
            line(item)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { step = max($0, 1) }
                .background {
                    if isDragged {
                        PanelLook.lineShape
                            .fill(Theme.chosen)
                            .shadow(color: .black.opacity(0.18), radius: 6, y: 2)
                            .padding(.horizontal, PanelLook.inset)
                    }
                }
                .offset(y: isDragged ? drag.offset : 0)
                // The gap is drawn where the line is laid out, which the
                // offset does not move.
                .background {
                    if isDragged {
                        PanelLook.lineShape
                            .fill(Theme.accentFill)
                            .padding(.horizontal, PanelLook.inset)
                            .accessibilityHidden(true)
                    }
                }
                .zIndex(isDragged ? 1 : 0)
                // The line held lets go of its tap, so lifting it does not
                // open it, and keeps its look.
                .disabled(isDragged)
                .environment(\.isPanelLineHeld, isDragged)
                .gesture(HoldGesture(isEnabled: items.count > 1) {
                    drag.begin(item.id, in: items.map(\.id))
                } moved: { distance in
                    if drag.id == item.id { drag.update(translation: distance, step: step) }
                } ended: { isLetGo in
                    drop(isMove: isLetGo)
                })
                .accessibilityActions {
                    if let index = items.firstIndex(where: { $0.id == item.id }) {
                        if index > 0 { Button("Move Up") { swap(index, index - 1) } }
                        if index < items.count - 1 { Button("Move Down") { swap(index, index + 1) } }
                    }
                }
        }
        .sensoryFeedback(.impact, trigger: drag.id) { _, id in id != nil }
    }

    /// A finger taken away by the system, as by a call, moves nothing.
    private func drop(isMove: Bool) {
        guard drag.id != nil else { return }
        if isMove, drag.didMove { move(drag.order) }
        // Once the items have their new order, a turn later.
        Task { withAnimation(Theme.motion) { drag = PanelReorder() } }
    }

    private func swap(_ index: Int, _ other: Int) {
        var ids = items.map(\.id)
        ids.swapAt(index, other)
        move(ids)
    }
}

/// A finger held still, then moved: UIKit's own, which leaves a scroll
/// view its drags and a button its taps. It runs beside the button's own
/// gesture, and lets a scroll that began first keep the finger.
struct HoldGesture: UIGestureRecognizerRepresentable {
    var isEnabled = true
    let began: () -> Void
    /// How far the finger is from where it was held, downward.
    var moved: (CGFloat) -> Void = { _ in }
    /// Whether the finger let go, rather than the system taking it away.
    var ended: (Bool) -> Void = { _ in }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var start: CGFloat = 0

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            !(other is UIPanGestureRecognizer)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.35
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        // On the screen: the line itself moves with the finger.
        let place = recognizer.location(in: nil).y
        switch recognizer.state {
        case .began:
            context.coordinator.start = place
            began()
        case .changed: moved(place - context.coordinator.start)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}
