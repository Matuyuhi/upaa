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

    /// VoiceOver goes on with the text it has until it hears that the text is another, so it is told after a frame. Nothing is
    /// read or kept for it while it is off.
    func tellVoiceOver() {
        guard NSWorkspace.shared.isVoiceOverEnabled else {
            told = nil
            return
        }
        let now = paneText.screen, last = told
        // TEMPORARY
        let trial = ProcessInfo.processInfo.environment["UPAA_AX_TELL"] ?? "plain"
        if trial != "plain", let last {
            told = now
            if now.text != last.text { NSAccessibility.post(element: paneText, notification: .valueChanged) }
            guard now.selection != last.selection else { return }
            if trial == "rows" {
                NSAccessibility.post(element: paneText, notification: .selectedTextChanged)
                NSAccessibility.post(element: paneText, notification: .selectedRowsChanged)
                NSAccessibility.post(element: paneText, notification: .selectedColumnsChanged)
                return
            }
            var info: [String: Any] = [
                "AXTextStateChangeType": 0, "AXTextSelectionDirection": 0, "AXTextSelectionGranularity": 0, "AXTextStateSync": true,
                "AXTextChangeElement": paneText,
            ]
            if trial == "move" {
                let moved = now.selection.location - last.selection.location
                info["AXTextStateChangeType"] = now.selection.length > 0 ? 3 : 2
                info["AXTextSelectionDirection"] = moved < 0 ? 3 : 4
                info["AXTextSelectionGranularity"] = now.selection.length > 0 ? 8 : abs(moved) == 1 ? 1 : now.row(at: now.selection.location) == now.row(at: last.selection.location) ? 2 : 3
            }
            NSAccessibility.post(
                element: paneText, notification: .selectedTextChanged,
                userInfo: Dictionary(uniqueKeysWithValues: info.map { (NSAccessibility.NotificationUserInfoKey(rawValue: $0), $1) }))
            return
        }
        told = now
        if now.text != last?.text { NSAccessibility.post(element: paneText, notification: .valueChanged) }
        if now.selection != last?.selection { NSAccessibility.post(element: paneText, notification: .selectedTextChanged) }
    }
}
