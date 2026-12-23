import AppKit

/// Holds a zoomed pane's place in its split view while the pane fills the tab (TabbedWindow.toggleZoom).
final class ZoomSlot: NSView {
    let pane: TerminalView

    init(_ pane: TerminalView) {
        self.pane = pane
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}
