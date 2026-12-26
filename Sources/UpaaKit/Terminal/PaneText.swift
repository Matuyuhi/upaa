import AppKit

/// What VoiceOver gets of a pane, and any other app that the user lets read the screen (#700): a text area with the text in
/// view, where the cursor is and what is selected. It is read from the session when asked for and not kept, so it costs
/// nothing while nobody asks. What the terminal does not show, as a password being typed, is not in it either.
/// An element of its own, and not the pane, since VoiceOver does not get to what is in a text area: the find bar and ssh's
/// questions, which are over the pane.
final class PaneText: NSAccessibilityElement {
    /// An app that reads it can keep it for longer than there is a pane.
    private weak var pane: TerminalView?

    init(of pane: TerminalView) {
        self.pane = pane
    }

    var screen: ScreenText {
        pane.map { $0.renderer.screenText(of: $0.session, cols: $0.gridSize.cols, rows: $0.gridSize.rows) } ?? .empty
    }

    override func isAccessibilityElement() -> Bool { pane != nil }

    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }

    override func accessibilityLabel() -> String? { pane?.session.name }

    // MARK: Its place in the window

    override func accessibilityParent() -> Any? { pane.flatMap { NSAccessibility.unignoredAncestor(of: $0) } }

    override func accessibilityWindow() -> Any? { pane?.window }

    override func accessibilityTopLevelUIElement() -> Any? { pane?.window }

    override func accessibilityFrame() -> NSRect {
        pane.map { NSAccessibility.screenRect(fromView: $0, rect: $0.bounds) } ?? .zero
    }

    override func isAccessibilityFocused() -> Bool { pane.map { $0.window?.firstResponder === $0 } ?? false }

    override func setAccessibilityFocused(_ focused: Bool) {
        if focused { pane?.window?.makeFirstResponder(pane) }
    }

    // MARK: Its text

    override func accessibilityValue() -> Any? { screen.text }

    override func accessibilityNumberOfCharacters() -> Int { screen.length }

    override func accessibilityVisibleCharacterRange() -> NSRange { NSRange(location: 0, length: screen.length) }

    /// All of it, also what is out of view, as Copy takes it.
    override func accessibilitySelectedText() -> String? { pane?.session.selectionText() ?? "" }

    override func accessibilitySelectedTextRange() -> NSRange { screen.selection }

    // TEMPORARY
    private let trial = ProcessInfo.processInfo.environment["UPAA_AX_TELL"] ?? "ranges"

    override func accessibilitySelectedTextRanges() -> [NSValue]? { [NSValue(range: screen.selection)] }

    override func setAccessibilitySelectedTextRange(_ range: NSRange) { print("asked to select \(range)") }

    override func setAccessibilitySelectedTextRanges(_ ranges: [NSValue]?) { print("asked to select \(ranges ?? [])") }

    override func isAccessibilitySelectorAllowed(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(setAccessibilitySelectedTextRange(_:)), #selector(setAccessibilitySelectedTextRanges(_:)): trial.contains("set")
        case #selector(accessibilitySelectedTextRanges): trial.contains("ranges")
        default: super.isAccessibilitySelectorAllowed(selector)
        }
    }

    override func accessibilityInsertionPointLineNumber() -> Int {
        let now = screen
        return now.row(at: now.selection.location)
    }

    override func accessibilityLine(for index: Int) -> Int { screen.row(at: index) }

    override func accessibilityRange(forLine line: Int) -> NSRange { screen.range(ofRow: line) }

    override func accessibilityRange(for index: Int) -> NSRange { screen.character(at: index) }

    /// The character at a place on the Mac's screen, as VoiceOver asks for the one under the pointer.
    override func accessibilityRange(for point: NSPoint) -> NSRange {
        guard let pane, let cell = pane.cell(atScreen: point) else { return screen.character(at: 0) }
        return screen.character(col: cell.col, row: cell.row)
    }

    override func accessibilityString(for range: NSRange) -> String? { screen.string(in: range) }

    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        NSAttributedString(string: screen.string(in: range))
    }

    /// Where VoiceOver draws its cursor around a word or a line.
    override func accessibilityFrame(for range: NSRange) -> NSRect {
        guard let pane, let cells = screen.cells(of: range) else { return .zero }
        let first = pane.frame(of: (cells.cols.lowerBound, cells.rows.lowerBound))
        let last = pane.frame(of: (cells.cols.upperBound, cells.rows.upperBound))
        return NSAccessibility.screenRect(fromView: pane, rect: first.union(last))
    }
}
