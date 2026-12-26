import AppKit

// TEMPORARY: the text as an element of its own in the pane, to compare with the pane as the text area (#700).
enum Trial {
    static let hoisted = ProcessInfo.processInfo.environment["UPAA_AX"] == "hoisted"
    static let quiet = ProcessInfo.processInfo.environment["UPAA_AX_CURSOR"] == "off"
}

final class PaneText: NSAccessibilityElement {
    private unowned let pane: TerminalView
    init(_ pane: TerminalView) { self.pane = pane; super.init() }
    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityParent() -> Any? { NSAccessibility.unignoredAncestor(of: pane) }
    override func accessibilityWindow() -> Any? { pane.window }
    override func accessibilityTopLevelUIElement() -> Any? { pane.window }
    override func accessibilityFrame() -> NSRect { NSAccessibility.screenRect(fromView: pane, rect: pane.bounds) }
    override func isAccessibilityFocused() -> Bool { pane.window?.firstResponder === pane }
    override func setAccessibilityFocused(_ focused: Bool) { if focused { pane.window?.makeFirstResponder(pane) } }
    override func accessibilityRole() -> NSAccessibility.Role? { .textArea }
    override func accessibilityLabel() -> String? { pane.accessibilityLabel() }
    override func accessibilityValue() -> Any? { pane.accessibilityValue() }
    override func accessibilityNumberOfCharacters() -> Int { pane.accessibilityNumberOfCharacters() }
    override func accessibilityVisibleCharacterRange() -> NSRange { pane.accessibilityVisibleCharacterRange() }
    override func accessibilitySelectedText() -> String? { pane.accessibilitySelectedText() }
    override func accessibilitySelectedTextRange() -> NSRange { pane.accessibilitySelectedTextRange() }
    override func accessibilityInsertionPointLineNumber() -> Int { pane.accessibilityInsertionPointLineNumber() }
    override func accessibilityLine(for index: Int) -> Int { pane.accessibilityLine(for: index) }
    override func accessibilityRange(forLine line: Int) -> NSRange { pane.accessibilityRange(forLine: line) }
    override func accessibilityRange(for index: Int) -> NSRange { pane.accessibilityRange(for: index) }
    override func accessibilityRange(for point: NSPoint) -> NSRange { pane.accessibilityRange(for: point) }
    override func accessibilityString(for range: NSRange) -> String? { pane.accessibilityString(for: range) }
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? { pane.accessibilityAttributedString(for: range) }
    override func accessibilityFrame(for range: NSRange) -> NSRect { pane.accessibilityFrame(for: range) }
}
