import SwiftUI

private struct RowReorderKey: TransactionKey {
    static let defaultValue = false
}

extension Transaction {
    /// Lets a dragged row's motion pass through `OptionsForm`, which clears
    /// other animations so lines come and go at once.
    var isRowReorder: Bool {
        get { self[RowReorderKey.self] }
        set { self[RowReorderKey.self] = newValue }
    }
}

/// Reorderable lines inside a macOS grouped `Form`, where SwiftUI's `onMove`
/// does nothing: dragging a row lifts it under the pointer while its
/// neighbours glide aside on `Theme.motion`, and `save` is called once on
/// drop if the order changed.
struct MovableRows<Item: Identifiable, Content: View>: View where Item.ID == String {
    let items: [Item]
    let save: ([String]) -> Void
    @ViewBuilder let content: (Item) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Provisional order shown while dragging and until the model delivers
    /// the new order.
    @State private var order: [String] = []
    @State private var draggedID: String?
    /// Where the dragged row started along the list, in points from rank 0.
    @State private var dragStart: CGFloat = 0
    /// Real vertical step between adjacent rows (Form insets and separator
    /// included), frozen for the active drag.
    @State private var dragStep: CGFloat = 0
    /// How far the dragged row is offset from its current rank in `order`.
    @State private var dragOffset: CGFloat = 0
    /// Resting global `minY` of each row, recorded only while at rest.
    @State private var tops: [String: CGFloat] = [:]
    /// Last measured step and row height, used if a drag starts before two
    /// adjacent resting positions are in `tops`.
    @State private var lastStep: CGFloat = 0
    @State private var rowHeight: CGFloat = 0
    /// Reset automatically by SwiftUI if a drag is cancelled without `onEnded`.
    @GestureState private var activeDrag: String?

    init(_ items: [Item], save: @escaping ([String]) -> Void, @ViewBuilder content: @escaping (Item) -> Content) {
        self.items = items
        self.save = save
        self.content = content
    }

    private var ids: [String] { items.map(\.id) }

    private var shown: [Item] {
        guard !order.isEmpty else { return items }
        let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var ordered = order.compactMap { byID[$0] }
        if ordered.count < items.count {
            let seen = Set(order)
            ordered += items.filter { !seen.contains($0.id) }
        }
        return ordered
    }

    private var displayedIDs: [String] { shown.map(\.id) }

    var body: some View {
        let shown = shown
        let count = shown.count
        ForEach(Array(shown.enumerated()), id: \.element.id) { index, item in
            row(item, at: index, count: count)
        }
        // The model has the new order: the rows follow it again.
        .onChange(of: ids) {
            if draggedID == nil { order = [] }
        }
        .onChange(of: activeDrag) { _, active in
            if active == nil, draggedID != nil { cancel() }
        }
    }

    private func row(_ item: Item, at index: Int, count: Int) -> some View {
        let id = item.id
        let isDragged = draggedID == id
        return content(item)
            .contentShape(.rect)
            .onGeometryChange(for: RowMeasure.self) { proxy in
                let frame = proxy.frame(in: .global)
                return RowMeasure(minY: frame.minY, height: frame.height, isAtRest: draggedID == nil)
            } action: { measure in
                guard measure.isAtRest else { return }
                tops[id] = measure.minY
                if measure.height > 0 { rowHeight = measure.height }
                let measured = measuredStep(for: displayedIDs)
                if measured > 0 { lastStep = measured }
            }
            .background {
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .fill(isDragged ? Theme.raised : .clear)
                    .shadow(color: .black.opacity(isDragged ? 0.18 : 0), radius: 6, y: 2)
                    .padding(.horizontal, -8)
                    .padding(.vertical, -5)
            }
            .scaleEffect(isDragged && !reduceMotion ? 1.02 : 1)
            .offset(y: isDragged ? dragOffset : 0)
            .zIndex(isDragged ? 1 : 0)
            // The dragged row stays under the pointer while the others slide.
            .transaction(value: order) { if isDragged { $0.animation = nil } }
            .highPriorityGesture(dragGesture(for: id), isEnabled: count > 1)
            .accessibilityActions {
                if index > 0 {
                    Button(String(localized: "Move Up")) { move(id, by: -1) }
                }
                if index + 1 < count {
                    Button(String(localized: "Move Down")) { move(id, by: 1) }
                }
            }
    }

    private func dragGesture(for id: String) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .updating($activeDrag) { _, state, _ in
                if state == nil { state = id }
            }
            .onChanged { drag(id, by: $0.translation.height) }
            .onEnded { _ in drop() }
    }

    /// Real step between consecutive rows from their resting global `minY`.
    private func measuredStep(for current: [String]) -> CGFloat {
        var total: CGFloat = 0
        var pairs = 0
        for index in 0..<max(0, current.count - 1) {
            if let first = tops[current[index]], let second = tops[current[index + 1]] {
                let delta = second - first
                if delta > 1 {
                    total += delta
                    pairs += 1
                }
            }
        }
        return pairs > 0 ? total / CGFloat(pairs) : 0
    }

    private func drag(_ id: String, by translation: CGFloat) {
        guard items.count > 1 else { return }
        if draggedID == nil {
            let current = displayedIDs
            let step = measuredStep(for: current)
            let resolvedStep = step > 0 ? step : (lastStep > 0 ? lastStep : rowHeight)
            guard resolvedStep > 0, let index = current.firstIndex(of: id) else { return }
            order = current
            dragStep = resolvedStep
            dragStart = CGFloat(index) * resolvedStep
            animate(Theme.quick) { draggedID = id }
        }
        guard draggedID == id, dragStep > 0, let index = order.firstIndex(of: id) else { return }
        let maxY = CGFloat(order.count - 1) * dragStep
        let y = min(max(dragStart + translation, 0), maxY)
        let target = min(max(Int((y / dragStep).rounded()), 0), order.count - 1)
        if target != index {
            var moved = order
            let moving = moved.remove(at: index)
            moved.insert(moving, at: target)
            animate(Theme.motion) { order = moved }
        }
        dragOffset = y - CGFloat(target) * dragStep
    }

    private func drop() {
        guard draggedID != nil else { return }
        let changed = !order.isEmpty && order != ids
        let result = order
        if !changed { order = [] }
        animate(Theme.motion) {
            dragOffset = 0
            draggedID = nil
        }
        if changed { save(result) }
    }

    private func cancel() {
        guard draggedID != nil else { return }
        animate(Theme.motion) {
            order = []
            dragOffset = 0
            draggedID = nil
        }
    }

    private func move(_ id: String, by delta: Int) {
        var moved = displayedIDs
        guard let index = moved.firstIndex(of: id) else { return }
        let target = index + delta
        guard moved.indices.contains(target) else { return }
        moved.swapAt(index, target)
        animate(Theme.motion) { order = moved }
        save(moved)
    }

    private func animate(_ animation: Animation?, _ body: () -> Void) {
        var transaction = Transaction(animation: reduceMotion ? nil : animation)
        transaction.isRowReorder = true
        withTransaction(transaction, body)
    }
}

private struct RowMeasure: Equatable {
    let minY: CGFloat
    let height: CGFloat
    let isAtRest: Bool
}
