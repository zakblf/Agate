import AppKit

/// What a view of notes does with the pointer over its table.
@MainActor
protocol NoteTablePointer: AnyObject {
    func click(_ event: NSEvent)
    func rowMenu(for event: NSEvent) -> NSMenu?
    /// The pointer moved to a point of the table, or left it.
    func hover(at point: NSPoint?)
}

/// The table of a view of notes: clicks, the menu and the pointer go to
/// `pointer`, and nothing lights up under a floating window.
class NoteTable: NSTableView {
    weak var pointer: (any NoteTablePointer)?
    private var tracking: NSTrackingArea?

    /// A plain list in `scrollView`: no lines, no selection and no drag of
    /// its own, as the rows draw themselves.
    func fill(_ scrollView: NSScrollView, background: NSColor) {
        style = .plain
        backgroundColor = background
        gridStyleMask = []
        intercellSpacing = .zero
        selectionHighlightStyle = .none
        allowsTypeSelect = false
        focusRingType = .none
        rowSizeStyle = .custom
        scrollView.documentView = self
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.quietScrollers()
        scrollView.backgroundColor = background
        scrollView.drawsBackground = background != .clear
        scrollView.contentView.postsBoundsChangedNotifications = true
    }

    /// One column, as wide as the table, and no header.
    func useOneColumn() {
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("notes"))
        column.resizingMask = .autoresizingMask
        addTableColumn(column)
        headerView = nil
        columnAutoresizingStyle = .uniformColumnAutoresizingStyle
    }

    override func mouseDown(with event: NSEvent) {
        if let pointer {
            pointer.click(event)
        } else {
            super.mouseDown(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = menu(for: event) {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        pointer?.rowMenu(for: event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self,
            userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        guard window?.isUnderFloatingWindow != true else { return mouseExited(with: event) }
        pointer?.hover(at: convert(event.locationInWindow, from: nil))
        updateLinkCursor(for: event)
    }

    override func mouseExited(with event: NSEvent) {
        pointer?.hover(at: nil)
        updateLinkCursor(for: nil)
    }

    /// After a scroll, what is under the pointer is no longer the same.
    func hoverUnderPointer() {
        guard let window else { return }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        pointer?.hover(at: visibleRect.contains(point) && !window.isUnderFloatingWindow ? point : nil)
    }
}
