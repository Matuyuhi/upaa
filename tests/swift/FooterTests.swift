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

    /// Their chips are in the keys' place (#815).
    func testTheFoldedPanesAreThereInPlaceOfTheKeys() throws {
        let footer = Footer()
        footer.showKeys(Config(text: ""))
        let panes = [NSObject(), NSObject()], frame = NSRect(x: 0, y: 0, width: 1, height: 1)
        func chip(_ index: Int, _ state: PaneState, isNews: Bool) -> FoldedPane {
            FoldedPane(id: ObjectIdentifier(panes[index]), name: "zig build", state: state, isNews: isNews, frame: frame, tab: [frame])
        }
        func chips(in view: NSView) -> [PaneChip] { view.subviews.flatMap { ($0 as? PaneChip).map { [$0] } ?? chips(in: $0) } }
        var opened: [ObjectIdentifier] = []
        footer.onOpen = { opened.append($0) }
        footer.folded = [chip(0, .failed(code: 1), isNews: true), chip(1, .failed(code: 1), isNews: false)]
        // Only one that ended since it was folded says how, beside its mark.
        XCTAssertEqual(chips(in: footer).map(\.words), [["zig build", "failed (1)"], ["zig build"]])
        let keys = try footer.label("⌘D Split · ⌘F Find · ⌘B Tabs")
        XCTAssertTrue(keys.isHidden)
        let button = try XCTUnwrap(chips(in: footer)[1].subviews.compactMap { $0 as? Clickable }.first)
        XCTAssertEqual(button.accessibilityLabel(), "Folded pane: zig build, failed (1)")
        XCTAssertTrue(button.accessibilityPerformPress())
        XCTAssertEqual(opened, [ObjectIdentifier(panes[1])])
        // It fades as a chip comes or goes, not each time that one says something else.
        XCTAssertEqual(footer.layer?.animationKeys()?.isEmpty, false)
        footer.layer?.removeAllAnimations()
        footer.folded = [chip(0, .running, isNews: false), chip(1, .idle, isNews: false)]
        XCTAssertNotEqual(footer.layer?.animationKeys()?.isEmpty, false)
        footer.folded = []
        XCTAssertEqual(chips(in: footer).count, 0)
        XCTAssertFalse(keys.isHidden)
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
