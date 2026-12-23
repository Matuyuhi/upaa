import AppKit
import XCTest
@testable import UpaaKit

/// What the footer says at its end. What it says of an update is in TabbedWindowUpdateTests.
@MainActor
final class FooterTests: XCTestCase {
    func testItSaysTheFirstProblemAndHowManyMoreWhileThereAreAny() throws {
        let footer = Footer()
        let buttons = footer.subviews.flatMap(\.subviews).compactMap { $0 as? NSButton }
        let problem = try XCTUnwrap(buttons.first { $0.action == #selector(AppDelegate.showSettings(_:)) })
        XCTAssertTrue(problem.isHidden)
        for (problems, title) in [(["a"], "a"), (["a", "b", "c"], "a (2 more)"), ([], nil)] as [([String], String?)] {
            footer.problems = problems
            XCTAssertEqual(problem.isHidden ? nil : problem.title, title)
        }
    }

    func testACommandWithoutAKeyIsNotAmongTheKeys() {
        let footer = Footer()
        for (config, keys) in [("", "⌘D Split · ⌘F Find · ⌘B Tabs"), ("keybind = cmd+f=unbind", "⌘D Split · ⌘B Tabs"),
                               ("keybind = clear", "")] {
            footer.showKeys(Config(text: config))
            XCTAssertEqual(footer.words.last, keys)
        }
    }
}
