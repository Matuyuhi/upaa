import XCTest

/// Temporary: how AppKit gives Minimize its key. Taken out before the review.
@MainActor
final class TemporaryMinimizeTests: XCTestCase {
    @objc private func ownMinimize(_ sender: Any?) {}

    private func say(_ step: String, _ menu: NSMenu) {
        print("MINIMIZE \(step):", menu.items.map { "\($0.title) \($0.action.map(NSStringFromSelector) ?? "nil") key=\($0.keyEquivalent.debugDescription) hidden=\($0.isHidden)" })
    }

    func testPrint() {
        let plain = NSMenu(title: "File")
        let first = plain.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "")
        say("1 in a menu that is not the Window menu", plain)
        first.keyEquivalent = "x"
        first.keyEquivalent = ""
        say("2 there, set to x and emptied", plain)

        let window = NSMenu(title: "Window")
        let item = window.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "")
        say("3 before it is the Window menu", window)
        NSApplication.shared.windowsMenu = window
        say("4 as the Window menu", window)
        item.keyEquivalent = ""
        say("5 emptied", window)
        item.keyEquivalent = "j"
        say("6 set to j", window)
        item.keyEquivalent = ""
        say("7 emptied after j", window)
        item.action = #selector(ownMinimize(_:))
        say("8 with an action of upaa's own", window)
        item.keyEquivalent = ""
        say("9 emptied with that action", window)

        let own = NSMenu(title: "Window")
        own.addItem(withTitle: "Minimize", action: #selector(ownMinimize(_:)), keyEquivalent: "")
        NSApplication.shared.windowsMenu = own
        say("10 another Window menu, with only upaa's own action", own)
    }
}
