import AppKit

/// What VoiceOver gets of a pane, and any other app that the user lets read the screen (#700): a text area with the text in
/// view, where the cursor is and what is selected. It is read from the session when asked for and not kept, so it costs
/// nothing while nobody asks. What the terminal does not show, as a password being typed, is not in it either.
extension TerminalView {
    private var screenText: ScreenText { renderer.screenText(of: session, cols: gridSize.cols, rows: gridSize.rows) }

    override func isAccessibilityElement() -> Bool { !Trial.hoisted }

    override func accessibilityChildren() -> [Any]? {
        Trial.hoisted ? [trialText as Any] + (super.accessibilityChildren() ?? []) : super.accessibilityChildren()
    }

    override var accessibilityFocusedUIElement: Any? { Trial.hoisted ? trialText : super.accessibilityFocusedUIElement }

    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        let hit = super.accessibilityHitTest(point)
        return Trial.hoisted && (hit as? NSView).map { !$0.isDescendant(of: self) || $0 === self } ?? true ? trialText : hit
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }

    override func accessibilityLabel() -> String? { session.name }

    override func accessibilityValue() -> Any? { screenText.text }

    override func accessibilityNumberOfCharacters() -> Int { screenText.length }

    override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: screenText.length) }

    /// All of it, also what is out of view, as Copy takes it.
    override func accessibilitySelectedText() -> String? { session.selectionText() ?? "" }

    override func accessibilitySelectedTextRange() -> NSRange { screenText.selection }

    override func accessibilityInsertionPointLineNumber() -> Int {
        let text = screenText
        return text.row(at: text.selection.location)
    }

    override func accessibilityLine(for index: Int) -> Int { screenText.row(at: index) }

    override func accessibilityRange(forLine line: Int) -> NSRange { screenText.range(ofRow: line) }

    override func accessibilityRange(for index: Int) -> NSRange { screenText.character(at: index) }

    /// The character at a place on the Mac's screen, as VoiceOver asks for the one under the pointer.
    override func accessibilityRange(for point: NSPoint) -> NSRange {
        guard let window else { return screenText.character(at: 0) }
        let place = convert(window.convertPoint(fromScreen: point), from: nil)
        let cell = renderer.cell(x: place.x * scale, y: (bounds.height - place.y) * scale)
        return screenText.character(col: cell.col, row: cell.row)
    }

    override func accessibilityString(for range: NSRange) -> String? { screenText.string(in: range) }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        NSAttributedString(string: screenText.string(in: range))
    }

    /// Where VoiceOver draws its cursor around a word or a line.
    override func accessibilityFrame(for range: NSRange) -> NSRect {
        guard let cells = screenText.cells(of: range) else { return .zero }
        let first = frame(of: (cells.cols.lowerBound, cells.rows.lowerBound))
        let last = frame(of: (cells.cols.upperBound, cells.rows.upperBound))
        return NSAccessibility.screenRect(fromView: self, rect: first.union(last))
    }

    /// Tells VoiceOver, which reads what is selected then, or the character that the cursor is at.
    func tellSelectionChanged() {
        if !Trial.quiet { NSAccessibility.post(element: Trial.hoisted ? trialText : self, notification: .selectedTextChanged) }
    }
}
