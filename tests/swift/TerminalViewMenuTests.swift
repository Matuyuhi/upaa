import AppKit
import XCTest
@testable import UpaaKit

/// Which of a pane's menu items are on.
@MainActor
final class TerminalViewMenuTests: XCTestCase {
    /// #654.
    func testCopyIsOnOnlyWithASelection() throws {
        let window = try WindowOfNumberedPanes()
        let pane = window[1]
        let copy = NSMenuItem(title: "", action: #selector(TerminalView.copy(_:)), keyEquivalent: "")
        XCTAssertFalse(pane.validateMenuItem(copy))
        pane.selectAll(nil)
        XCTAssertTrue(pane.validateMenuItem(copy))
    }

    /// #673.
    func testCopyWithAKeyWithoutCmdDeselects() throws {
        let window = try WindowOfNumberedPanes()
        let pane = window[1]
        let clipboard = NSPasteboard(name: NSPasteboard.Name(UUID().uuidString))
        defer { clipboard.releaseGlobally() }
        for (key, modifiers, stays) in [("c", NSEvent.ModifierFlags.command, true), ("c", .control, false), ("", .command, true)] {
            let copy = NSMenuItem(title: "", action: #selector(TerminalView.copy(_:)), keyEquivalent: key)
            copy.keyEquivalentModifierMask = modifiers
            pane.selectAll(nil)
            pane.copySelection(to: clipboard, from: copy)
            XCTAssertEqual(clipboard.string(forType: .string)?.contains("ready"), true)
            XCTAssertEqual(pane.validateMenuItem(copy), stays, "\(modifiers) \(key)")
        }
    }
}
