import AppKit
import XCTest
@testable import UpaaKit

/// The toolbar's one line about the selected tab, while its Claude Code waits with a long line of its own (#350).
@MainActor
final class HeaderTests: XCTestCase {
    /// As Claude Code 2.1.355 sent it with a question (OSC 7501), which it cuts itself no shorter than this.
    private let line = "answer: Which color do you want for the very long question that goes on and on so that the line "
        + "in the header has to be cut somewhere before the end of the window? (Red · Blue)"

    private func header(room: CGFloat) -> Header {
        let header = Header()
        header.room = room
        header.show(name: "upaa", place: "~/upaa", branch: "main", waiting: ("Question", line))
        header.frame.size = header.fittingSize
        header.layoutSubtreeIfNeeded()
        return header
    }

    private func label(_ text: String, in view: NSView) throws -> NSTextField {
        func all(_ view: NSView) -> [NSTextField] {
            view.subviews.flatMap { ($0 as? NSTextField).map { [$0] } ?? all($0) }
        }
        return try XCTUnwrap(all(view).first { $0.stringValue == text })
    }

    func testALongLineIsCutToTheRoomAndTheRestStaysWhole() throws {
        let room: CGFloat = 500
        let header = header(room: room)
        XCTAssertEqual(header.frame.width, room, accuracy: 1)
        let cut = try label(line, in: header)
        XCTAssertLessThan(cut.frame.width, cut.intrinsicContentSize.width / 2)
        XCTAssertLessThanOrEqual(cut.convert(cut.bounds, to: header).maxX, room)
        for whole in ["upaa", "~/upaa", "main", "Question"] {
            let label = try label(whole, in: header)
            XCTAssertGreaterThanOrEqual(label.frame.width, label.intrinsicContentSize.width - 1, whole)
        }
    }

    func testWithRoomItIsNoWiderThanItsParts() throws {
        let header = header(room: 5000)
        XCTAssertLessThan(header.frame.width, header.room)
        let whole = try label(line, in: header)
        XCTAssertGreaterThanOrEqual(whole.frame.width, whole.intrinsicContentSize.width - 1)
    }
}
