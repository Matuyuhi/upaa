import AppKit

/// The AI tools' usage in a popover under the toolbar's button, while the tabs are along the top.
final class UsagePopover: NSObject, NSPopoverDelegate {
    /// Its width, and the most height it takes before its rows scroll. Its height otherwise follows the rows'.
    private static let width: CGFloat = 260
    private static let maxHeight: CGFloat = 420

    private var popover: NSPopover?
    /// The click whose press closed the popover: it closes on any press outside it, its button's too, and that click's
    /// release on the button, which runs the button's action, leaves it closed instead of opening it again.
    private var closingClick: Int?

    var isShown: Bool { popover?.isShown == true }

    /// Shows it under the toolbar's button (on macOS 13, under the toolbar), or closes it if it shows.
    func toggle(under button: NSToolbarItem?, in window: NSWindow) {
        if isShown { return close() }
        if let event = NSApp.currentEvent, event.type == .leftMouseUp, event.eventNumber == closingClick { return }
        guard let button else { return }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = content(of: popover)
        if #available(macOS 14.0, *) {
            popover.show(relativeTo: button)
        } else {
            popover.show(relativeTo: window.contentLayoutRect, of: window.contentView!, preferredEdge: .maxY)
        }
        self.popover = popover
    }

    func close() {
        if isShown { popover?.close() }
    }

    /// Shows the last read of the usage, and reads it again when it is due.
    func refresh() {
        if isShown { (popover?.contentViewController?.view as? UsagePanel)?.refresh() }
    }

    func popoverWillClose(_ notification: Notification) {
        closingClick = NSApp.currentEvent.flatMap { $0.type == .leftMouseDown ? $0.eventNumber : nil }
    }

    private func content(of popover: NSPopover) -> NSViewController {
        let content = NSViewController()
        let usage = UsagePanel(frame: NSRect(x: 0, y: 0, width: Self.width, height: Self.maxHeight), closable: false)
        usage.onResize = { [weak popover, weak content] height in
            let size = NSSize(width: Self.width, height: min(height, Self.maxHeight))
            content?.preferredContentSize = size
            if popover?.isShown == true { popover?.contentSize = size }
        }
        content.view = usage
        usage.onResize?(usage.contentHeight)
        return content
    }
}
