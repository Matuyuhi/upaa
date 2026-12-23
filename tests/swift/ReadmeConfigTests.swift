import XCTest
@testable import UpaaKit

/// The config file as the README describes it, which only a new major version may change (README, Compatibility).
@MainActor
final class ReadmeConfigTests: XCTestCase {
    private final class RecentTabs: NSObject, NSMenuDelegate {}

    /// The part of the README after start, up to end.
    private func readme(after start: String, upTo end: String) throws -> Substring {
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: checkout.appendingPathComponent("README.md"), encoding: .utf8)
        let from = try XCTUnwrap(text.range(of: start), start).upperBound
        return try text[from..<XCTUnwrap(text.range(of: end, range: from..<text.endIndex), end).lowerBound]
    }

    /// The words in `code` in a text, in order.
    private func code(in text: Substring) -> [String] {
        text.split(separator: "`", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map { String($0.element) }
    }

    func testEachLineOfTheExampleIsRead() throws {
        let example = try readme(after: "```\nfont-family", upTo: "\n```")
        let config = Config(text: "font-family" + example)
        XCTAssertEqual(config.problems.map(\.text), [])
        // The first line and the last.
        XCTAssertEqual(config.fontFamily, "JetBrains Mono")
        // Shift with a letter is the capital letter, as in a menu item.
        XCTAssertTrue(config.keybinds.contains { $0.key == "B" && $0.modifiers == .command && $0.action == "toggle_tab_bar" }, "\(config.keybinds)")
    }

    func testTheCommandsAreThoseOfTheMenus() throws {
        var named: [String] = []
        for word in code(in: try readme(after: "The commands `keybind` takes", upTo: "\nA key is ")) {
            // `goto_split:up` (`down`, `left`, `right`)
            let direction = ["down", "left", "right"].contains(word)
            named.append(direction ? named.last(where: { $0.contains(":up") })!.replacingOccurrences(of: ":up", with: ":" + word) : word)
        }
        // `goto_tab:1` to `goto_tab:8`
        named += (2...7).map { "goto_tab:\($0)" }
        let recentTabs = RecentTabs()
        _ = UpaaApp.makeMainMenu(recentTabs: recentTabs)
        XCTAssertEqual(named.sorted(), UpaaApp.commands.keys.sorted())
    }

    func testEachKeyItNamesCanBeBound() throws {
        let keys = code(in: try readme(after: "\nA key is ", upTo: " Option-Left "))
        XCTAssertTrue(keys.contains("bracket_right"), "\(keys)")
        for key in keys + (2...19).map({ "f\($0)" }) + ["a", "1", "/"] {
            XCTAssertEqual(Config(text: "keybind = ctrl+\(key)=new_tab").problems.map(\.text), [], key)
        }
    }
}
