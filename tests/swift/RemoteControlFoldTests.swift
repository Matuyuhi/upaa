import XCTest
@testable import UpaaKit

/// Folding panes with the upaa command (#815), which asks for no permission, as focus does not.
@MainActor
final class RemoteControlFoldTests: RemoteControlTestCase {
    func testFoldFoldsAPaneOrOpensItAndSaysWhich() throws {
        window = try WindowOfNumberedPanes()
        window.tabs.splitRight(nil)
        try choose(.deny, tab: 0)
        for (text, folded) in [("folded\n", [window[1]]), ("open\n", [])] {
            let fold = try upaa("fold", "--pane", id(1))
            XCTAssertEqual(fold.code, 0)
            XCTAssertEqual(fold.text, text)
            XCTAssertEqual(window.tabs.tabs[0].folded, folded)
            XCTAssertEqual(window.order, "1+2*")
        }
        XCTAssertEqual(try upaa("fold", "--pane", id(1)).code, 0)
        XCTAssertEqual(try upaa("fold", "--pane", id(2)).code, 1, "the only open one")
        XCTAssertEqual(window.tabs.tabs[0].folded, [window[1]])
    }

    func testSplitOpensAFoldedPane() throws {
        window = try WindowOfNumberedPanes()
        for (number, options) in [(2, ["--folded"]), (3, ["--down", "--folded"])] {
            let split = end(try start(["split"] + options + ["--pane", id(1)]))
            XCTAssertEqual(split.code, 0)
            XCTAssertEqual(split.text, id(number) + "\n")
        }
        XCTAssertEqual(window.order, "1*+3+2")
        XCTAssertEqual(window.tabs.tabs[0].folded, [window[2], window[3]])
        XCTAssertEqual(try upaa("new-tab", "--folded", "--pane", id(1)).code, Int32(RemoteControl.usageCode))
        XCTAssertEqual(window.order, "1*+3+2")
    }
}
