import AppKit

/// Text typed through an input method, as Japanese is.
extension TerminalView: NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        // Plain typing also arrives here, so this draws only when a composition ends. An extra frame before the
        // shell echoes the character would push the echo to a later display refresh.
        unmarkText()
        if insertedText != nil {
            insertedText! += text
        } else {
            // Input that does not go through keyDown (such as the character viewer).
            session.write(text)
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let attributed = string as? NSAttributedString {
            markedText = NSMutableAttributedString(attributedString: attributed)
        } else {
            markedText = NSMutableAttributedString(string: string as? String ?? "")
        }
        redraw()
    }

    func unmarkText() {
        guard hasMarkedText() else { return }
        markedText = NSMutableAttributedString()
        redraw()
    }

    func hasMarkedText() -> Bool {
        markedText.length > 0
    }

    func markedRange() -> NSRange {
        hasMarkedText() ? NSRange(location: 0, length: markedText.length) : NSRange(location: NSNotFound, length: 0)
    }

    func selectedRange() -> NSRange {
        NSRange(location: NSNotFound, length: 0)
    }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        nil
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] {
        []
    }

    /// Screen rect of the cursor cell (where composition starts). The input method shows its candidate window below it.
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window, let cursor else { return .zero }
        return window.convertToScreen(convert(frame(of: cursor), to: nil))
    }

    /// The cursor's cell as of the last frame, also while the program hides the cursor.
    var cursorFrame: NSRect? { renderer.cursorCell.map(frame(of:)) }

    private func frame(of cursor: (col: Int, row: Int)) -> NSRect {
        // Renderer works in drawable pixels from the top-left; the view is in points from the bottom-left.
        let cell = renderer.cellSize
        let x = CGFloat(renderer.padding.horizontal + cursor.col * cell.width) / scale
        let top = CGFloat(renderer.padding.top + cursor.row * cell.height) / scale
        let height = CGFloat(cell.height) / scale
        return NSRect(x: x, y: bounds.height - top - height, width: CGFloat(cell.width) / scale, height: height)
    }

    func characterIndex(for point: NSPoint) -> Int {
        NSNotFound
    }
}
