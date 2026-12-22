import XCTest
@testable import UpaaKit

/// Temporary: prints what AppKit adds to the Window menu. Taken out before the review.
@MainActor
final class TemporaryWindowMenuTests: XCTestCase {
    private final class RecentTabs: NSObject, NSMenuDelegate {}

    private func dump(_ name: String, _ menu: NSMenu) {
        for item in menu.items {
            print("WINDOWMENU \(name) | \(item.isSeparatorItem ? "---" : item.title) | \(item.action.map(NSStringFromSelector) ?? "nil")",
                  "| key \(item.keyEquivalent.debugDescription) \(item.keyEquivalentModifierMask.rawValue)",
                  "| hidden \(item.isHidden) alternate \(item.isAlternate)")
        }
    }

    func testPrint() throws {
        let recentTabs = RecentTabs()
        let main = UpaaApp.makeMainMenu(recentTabs: recentTabs)
        let window = try XCTUnwrap(main.items.last?.submenu)
        dump("upaa before its keys", window)
        UpaaApp.bindKeys(Config())
        dump("upaa after its keys", window)

        for (name, key) in [("bare without a key", ""), ("bare with the key", "m")] {
            let menu = NSMenu(title: "Window")
            menu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: key)
            NSApplication.shared.windowsMenu = menu
            dump(name, menu)
        }
    }
}
