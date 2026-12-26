import AppKit

/// Puts the pane's text (PaneText) with the views over the pane, for VoiceOver (#700).
extension TerminalView {
    override func accessibilityChildren() -> [Any]? { [paneText as Any] + (super.accessibilityChildren() ?? []) }

    override var accessibilityFocusedUIElement: Any? { paneText }

    /// The text, where none of those views is.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window, let superview,
              let view = hitTest(superview.convert(window.convertPoint(fromScreen: point), from: nil)), view !== self
        else { return paneText }
        return view.accessibilityHitTest(point)
    }

    /// The cell at a place on the Mac's screen, nil out of a window.
    func cell(atScreen point: NSPoint) -> (col: Int, row: Int)? {
        guard let window else { return nil }
        let place = convert(window.convertPoint(fromScreen: point), from: nil)
        return renderer.cell(x: place.x * scale, y: (bounds.height - place.y) * scale)
    }

    /// VoiceOver goes on with the text it has until it hears of another, so it is told after a frame: of the cursor or the
    /// selection first, then of the text, as Terminal.app does. Nothing is read or kept for it while it is off.
    func tellVoiceOver() {
        guard NSWorkspace.shared.isVoiceOverEnabled else {
            told = nil
            return
        }
        let now = paneText.screen, last = told
        told = now
        if now.selection != last?.selection { NSAccessibility.post(element: paneText, notification: .selectedTextChanged) }
        if now.text != last?.text { NSAccessibility.post(element: paneText, notification: .valueChanged) }
    }
}
