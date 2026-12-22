import AppKit
import SwiftUI
import VaultKit

/// The models the robot lists: what the chat's apps and providers offer,
/// and the row the arrows are on.
@MainActor
@Observable
final class ModelPicker {
    struct Option: Identifiable {
        let source: ModelSource
        let info: ChatModelInfo
        var id: ChatModelRef { ChatModelRef(provider: source.id, model: info.id) }
    }

    private(set) var isShown = false
    /// What is searched, once there are more models than fit.
    var query = "" {
        didSet { if query != oldValue { selection = options.first?.id } }
    }
    var selection: ChatModelRef?

    /// Past this many, the models are under the name of what offers them,
    /// with a search over them.
    static let flatLimit = 12

    var isLong: Bool { all.count > Self.flatLimit }

    private var all: [Option] {
        let settings = AISettings.shared
        return settings.sources.flatMap { source in
            (settings.models[source.id] ?? []).map { Option(source: source, info: $0) }
        }
    }

    var options: [Option] {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return all }
        return all.filter { $0.info.name.localizedStandardContains(text) || $0.source.name.localizedStandardContains(text) }
    }

    func toggle() {
        if isShown {
            close()
        } else {
            query = ""
            selection = AISettings.shared.model
            isShown = true
        }
    }

    func close() {
        if isShown { isShown = false }
    }

    func move(_ step: Int) {
        let ids = options.map(\.id)
        guard !ids.isEmpty else { return }
        guard let index = selection.flatMap({ ids.firstIndex(of: $0) }) else {
            selection = step > 0 ? ids.first : ids.last
            return
        }
        selection = ids[(index + step + ids.count) % ids.count]
    }

    /// The chat answers with `id`, or with the row the arrows are on.
    func pick(_ id: ChatModelRef? = nil) {
        if let id = id ?? selection { AISettings.shared.model = id }
        close()
    }
}

/// The models on one panel of glass over the robot, as “@” has its names:
/// each with its logo, the one in use checked.
struct ModelList: View {
    @Bindable var picker: ModelPicker
    /// As wide as the button under it, whose click is its own.
    let button: CGFloat
    @FocusState private var isSearching: Bool

    private static let rowHeight: CGFloat = 34
    private static let mostRows: CGFloat = 8.5

    var body: some View {
        let options = picker.options
        let isLong = picker.isLong
        VStack(alignment: .leading, spacing: 0) {
            if isLong {
                search
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(AISettings.shared.sources) { source in
                            section(source, options.filter { $0.source == source }, isTitled: isLong)
                        }
                    }
                }
                .scrollIndicators(.never)
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: height(of: options, isTitled: isLong))
                .onAppear {
                    if isLong, let selection = picker.selection { proxy.scrollTo(selection, anchor: .center) }
                }
                .onChange(of: picker.selection) {
                    if let selection = picker.selection { proxy.scrollTo(selection) }
                }
            }
        }
        .padding(6)
        .frame(width: 250)
        .background(ClicksOutside(below: button) { picker.close() })
        .glassEffect(.regular, in: .rect(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Models"))
    }

    @ViewBuilder
    private func section(_ source: ModelSource, _ options: [ModelPicker.Option], isTitled: Bool) -> some View {
        if isTitled, !options.isEmpty {
            Text(source.name)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(Theme.tertiaryText)
                .padding(.horizontal, 10)
                .frame(height: Self.titleHeight, alignment: .bottomLeading)
                .padding(.bottom, Self.titleGap)
        }
        ForEach(options) { option in
            row(option)
        }
        if let error = Self.error(of: source, query: picker.query) {
            HStack(spacing: 10) {
                ModelLogo(source: source, size: 20)
                Text("Can't Reach \(source.name)")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.tertiaryText)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .frame(height: Self.rowHeight)
            .help(error)
        }
    }

    private func row(_ option: ModelPicker.Option) -> some View {
        let isUsed = AISettings.shared.model == option.id
        return HStack(spacing: 10) {
            ModelLogo(source: option.source, size: 20)
            Text(option.info.name)
                .font(.system(size: 13.5))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if isUsed {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: Self.rowHeight)
        .background(option.id == picker.selection ? Theme.fill : .clear, in: .rect(cornerRadius: 12, style: .continuous))
        .contentShape(.rect)
        .onHover { if $0 { picker.selection = option.id } }
        .onTapGesture { picker.pick(option.id) }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isUsed ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { picker.pick(option.id) }
        .id(option.id)
    }

    private var search: some View {
        TextField(String(localized: "Search Models"), text: $picker.query)
            .textFieldStyle(.plain)
            .font(.system(size: 13.5))
            .focused($isSearching)
            .padding(.horizontal, 10)
            .frame(height: Self.rowHeight)
            .onAppear { isSearching = true }
            .onSubmit { picker.pick() }
            .onKeyPress(.upArrow) { picker.move(-1); return .handled }
            .onKeyPress(.downArrow) { picker.move(1); return .handled }
            .onExitCommand { picker.close() }
    }

    private static let titleHeight: CGFloat = 24
    private static let titleGap: CGFloat = 4

    private static func error(of source: ModelSource, query: String) -> String? {
        query.isEmpty ? AISettings.shared.modelErrors[source.id] : nil
    }

    /// As tall as its rows, up to eight and a half: the half says there
    /// are more.
    private func height(of options: [ModelPicker.Option], isTitled: Bool) -> CGFloat {
        let sources = AISettings.shared.sources
        let rows = options.count + sources.count { Self.error(of: $0, query: picker.query) != nil }
        let titles = isTitled ? Set(options.map(\.source)).count : 0
        let whole = CGFloat(rows) * Self.rowHeight + CGFloat(titles) * (Self.titleHeight + Self.titleGap)
        return min(whole, Self.mostRows * Self.rowHeight)
    }
}

/// Tells of a click anywhere but in the panel it is behind, or on the
/// button under it.
private struct ClicksOutside: NSViewRepresentable {
    let below: CGFloat
    let action: () -> Void

    func makeNSView(context: Context) -> Watcher { Watcher() }

    func updateNSView(_ view: Watcher, context: Context) {
        view.below = below
        view.action = action
    }

    static func dismantleNSView(_ view: Watcher, coordinator: ()) { view.stop() }

    final class Watcher: NSView {
        var below: CGFloat = 0
        var action: () -> Void = {}
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.follow(event) }
                return event
            }
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        private func follow(_ event: NSEvent) {
            if event.window === window {
                let point = convert(event.locationInWindow, from: nil)
                let isUnder = point.y < bounds.minY && (0...below).contains(point.x)
                if bounds.contains(point) || isUnder { return }
            }
            action()
        }
    }
}
