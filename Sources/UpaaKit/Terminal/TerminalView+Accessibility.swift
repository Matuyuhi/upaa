import AppKit

/// Puts the pane's text (PaneText) with the views over the pane, for VoiceOver (#700).
extension TerminalView {
    override func accessibilityChildren() -> [Any]? { [paneText as Any] + (super.accessibilityChildren() ?? []) }

    override var accessibilityFocusedUIElement: Any? { paneText }

    /// The text, where none of those views is.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window, let superview,
              hitTest(superview.convert(window.convertPoint(fromScreen: point), from: nil)) === self
        else { return super.accessibilityHitTest(point) }
        return paneText
    }

    /// The cell at a place on the Mac's screen, nil out of a window.
    func cell(atScreen point: NSPoint) -> (col: Int, row: Int)? {
        guard let window else { return nil }
        let place = convert(window.convertPoint(fromScreen: point), from: nil)
        return renderer.cell(x: place.x * scale, y: (bounds.height - place.y) * scale)
    }

    /// Tells VoiceOver, which reads what is selected then, or the character that the cursor is at.
    func tellSelectionChanged() {
        // TEMPORARY
        let trial = ProcessInfo.processInfo.environment["UPAA_AX_POST"]
        if trial == "none" { return }
        if trial == "value" { NSAccessibility.post(element: paneText, notification: .valueChanged) }
        NSAccessibility.post(element: paneText, notification: .selectedTextChanged)
    }
}
