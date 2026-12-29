import AppKit

/// What floats over a pane and can have the keyboard: a box or the find bar. What it gets and does not use stays away from the
/// terminal behind. Passed on, a key or a paste would be typed into the program there, and a press would be the program's or
/// start a selection.
class OverPane: NSView, NSMenuItemValidation {
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {}

    override func mouseDragged(with event: NSEvent) {}

    override func mouseUp(with event: NSEvent) {}

    override func rightMouseDown(with event: NSEvent) {}

    override func otherMouseDown(with event: NSEvent) {}

    /// A key that the button with the keyboard has no use for. It goes on to the window, as it would with no terminal behind.
    override func keyDown(with event: NSEvent) { window?.keyDown(with: event) }

    // The menus look for who takes Cmd-V from what has the keyboard on. A field takes it before this.
    @objc func paste(_ sender: Any?) {}

    @objc func pasteSelection(_ sender: Any?) {}

    func validateMenuItem(_ item: NSMenuItem) -> Bool { false }
}
