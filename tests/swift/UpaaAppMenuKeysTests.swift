import XCTest
@testable import UpaaKit

/// The keys that the config's keybind lines give the main menu's items.
@MainActor
final class UpaaAppMenuKeysTests: XCTestCase {
    /// Kept, since a menu does not keep its delegate.
    private final class RecentTabs: NSObject, NSMenuDelegate {}
    private let recentTabs = RecentTabs()
    private var menu: NSMenu!

    override func setUp() async throws {
        menu = UpaaApp.makeMainMenu(recentTabs: recentTabs)
    }

    private func items(in menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { [$0] + ($0.submenu.map(items(in:)) ?? []) }
    }

    /// The items that a key reaches.
    private func items(for key: String, _ modifiers: NSEvent.ModifierFlags) -> [NSMenuItem] {
        items(in: menu).filter { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }
    }

    func testEachDefaultKeyReachesItsCommandAndNoOther() throws {
        let config = Config()
        UpaaApp.bindKeys(config)
        XCTAssertFalse(config.keybinds.isEmpty)
        for bind in config.keybinds {
            let command = try XCTUnwrap(UpaaApp.commands[bind.action], "\(bind.action) has no menu item")
            let reached = items(for: bind.key, bind.modifiers)
            XCTAssertEqual(reached.count, 1, bind.action)
            XCTAssertEqual(reached.first?.action, command.action, bind.action)
            XCTAssertEqual(reached.first?.tag, command.tag, bind.action)
        }
    }

    func testEachItemsCommandIsOneThatALineCanName() {
        for command in UpaaApp.commands.keys {
            let config = Config(text: "keybind = ctrl+f5=\(command)")
            XCTAssertEqual(config.problems.map(\.text), [], command)
            XCTAssertEqual(config.keybinds.last?.action, command)
        }
    }

    func testALineTakesAKeyFromTheCommandThatHadIt() {
        UpaaApp.bindKeys(Config(text: "keybind = super+t=close_tab"))
        XCTAssertEqual(items(for: "t", .command).map(\.action), [UpaaApp.commands["close_tab"]?.action])
    }

    /// Undo, Redo and Cut, for text fields, have the keys of every Mac app until a line has them (#629).
    func testALineTakesAKeyFromTheItemsForTextFields() {
        for (line, key, action) in [("super+z", "z", "undo:"), ("super+shift+z", "Z", "redo:"), ("super+x", "x", "cut:")] {
            UpaaApp.bindKeys(Config())
            XCTAssertEqual(items(for: key, .command).map(\.action), [Selector((action))], line)
            UpaaApp.bindKeys(Config(text: "keybind = \(line)=new_tab"))
            XCTAssertEqual(items(for: key, .command).map(\.action), [UpaaApp.commands["new_tab"]?.action], line)
        }
    }

    private final class Presses: NSObject {
        var count = 0
        @objc func press(_ sender: Any?) { count += 1 }
    }

    /// F13 to F20 are on larger keyboards (#463).
    func testAPressOfEachFunctionKeyRunsItsCommand() throws {
        // Carbon's kVK_F1 to kVK_F20.
        let codes: [UInt16] = [122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]
        let presses = Presses()
        let item = try XCTUnwrap(UpaaApp.commands["new_tab"])
        item.target = presses
        item.action = #selector(Presses.press(_:))
        for (index, code) in codes.enumerated() {
            UpaaApp.bindKeys(Config(text: "keybind = f\(index + 1)=new_tab"))
            let character = String(try XCTUnwrap(UnicodeScalar(NSF1FunctionKey + index)))
            let event = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: 0, context: nil,
                characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code))
            XCTAssertTrue(menu.performKeyEquivalent(with: event), "F\(index + 1)")
            XCTAssertEqual(presses.count, index + 1, "F\(index + 1)")
        }
    }

    /// Reading the file again does not leave the keys of the last time.
    func testAKeyIsGoneOnceItsLineIs() {
        UpaaApp.bindKeys(Config(text: "keybind = super+f5=new_tab\nkeybind = super+f6=new_tab"))
        let count = items(in: menu).count
        XCTAssertEqual(items(for: "\u{F708}", .command).count, 1)
        XCTAssertEqual(items(for: "\u{F709}", .command).count, 1)
        UpaaApp.bindKeys(Config())
        XCTAssertEqual(items(for: "\u{F708}", .command).count, 0)
        XCTAssertEqual(items(for: "\u{F709}", .command).count, 0)
        XCTAssertEqual(items(in: menu).count, count - 2)
    }

    /// AppKit gives Minimize Cmd-M by itself, which has to go too (#454).
    func testClearTakesTheKeyOffEveryCommand() {
        // In a new menu, and in one that had the keys, as when the file changes while upaa runs.
        for had in [false, true] {
            menu = UpaaApp.makeMainMenu(recentTabs: recentTabs)
            if had { UpaaApp.bindKeys(Config()) }
            UpaaApp.bindKeys(Config(text: "keybind = clear"))
            // Those for text fields are not commands.
            XCTAssertEqual(items(in: menu).filter { !$0.keyEquivalent.isEmpty }.map(\.title), ["Undo", "Redo", "Cut"], "had the keys: \(had)")
        }
    }

    func testWithoutClaudeCodeItsItemsAreHiddenAndHaveNoKeys() throws {
        UpaaApp.bindKeys(Config(text: "claude = false"))
        for command in UpaaApp.claudeCommands {
            let item = try XCTUnwrap(UpaaApp.commands[command])
            XCTAssertTrue(item.isHidden, command)
            XCTAssertEqual(item.keyEquivalent, "", command)
        }
        UpaaApp.bindKeys(Config())
        for command in UpaaApp.claudeCommands { XCTAssertEqual(UpaaApp.commands[command]?.isHidden, false, command) }
    }
}
