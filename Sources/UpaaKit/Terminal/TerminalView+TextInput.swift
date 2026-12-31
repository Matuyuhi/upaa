import AppKit

/// Text typed through an input method, as Japanese is.
extension TerminalView: NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        // Plain typing also arrives here, so this draws only when a composition ends. An extra frame before the
        // shell echoes the character would push the echo to a later display refresh.
        if !composition.isUntaken(text) { unmarkText() }
        if let text = composition.insert(text) { session.write(text) }
    }

    /// Takes the marked text away, also from the input method, and enters it as it shows or leaves it out. Left out also
    /// while a program asks for a password, which would get it unseen, as when the question comes (SecureInput).
    func endMarkedText(isEntered: Bool) {
        let text = markedText.text
        inputContext?.discardMarkedText()
        unmarkText()
        if isEntered, !session.hidesInput { session.write(text) }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        markedText = MarkedText(string, selected: selectedRange)
        // Back to the live screen, where the text shows, as typing a letter goes (Session.write).
        if hasMarkedText() { session.scroll(toTop: false) }
        redraw()
    }

    func unmarkText() {
        guard hasMarkedText() else { return }
        markedText = MarkedText()
        redraw()
    }

    func hasMarkedText() -> Bool {
        !markedText.text.isEmpty
    }

    func markedRange() -> NSRange {
        hasMarkedText() ? NSRange(location: 0, length: markedText.text.utf16.count) : NSRange(location: NSNotFound, length: 0)
    }

    func selectedRange() -> NSRange {
        NSRange(location: NSNotFound, length: 0)
    }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        nil
    }

    /// The underlines tell which clause is being converted (MarkedText).
    func validAttributesForMarkedText() -> [NSAttributedString.Key] {
        [.underlineStyle]
    }

    /// Screen rect of the range's first cell, or of the cursor's while nothing is composed. The input method shows its
    /// candidates below it, and asks for the clause it goes to before it says that this one is selected now.
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window, let cell = renderer.cell(at: range.location, of: markedText) else { return .zero }
        return window.convertToScreen(convert(frame(of: cell), to: nil))
    }

    /// The cursor's cell as of the last frame, also while the program hides the cursor.
    var cursorFrame: NSRect? { renderer.cursorCell.map(frame(of:)) }

    /// The place of rows of the grid, counted from the view's top; those out of view are past its edges.
    func frame(ofRows first: Int, count: Int) -> NSRect {
        frame(of: (0, first)).union(frame(of: (gridSize.cols - 1, first + count - 1)))
    }

    /// A cell's place in the view.
    func frame(of place: (col: Int, row: Int)) -> NSRect {
        // Renderer works in drawable pixels from the top-left; the view is in points from the bottom-left.
        let cell = renderer.cellSize
        let x = CGFloat(renderer.padding.horizontal + place.col * cell.width) / scale
        let top = CGFloat(renderer.padding.top + place.row * cell.height) / scale
        let height = CGFloat(cell.height) / scale
        return NSRect(x: x, y: bounds.height - top - height, width: CGFloat(cell.width) / scale, height: height)
    }

    func characterIndex(for point: NSPoint) -> Int {
        NSNotFound
    }
}
