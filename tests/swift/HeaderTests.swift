import AppKit
import XCTest
@testable import UpaaKit

/// What the toolbar's one line about the selected tab shows when it has no room for all of it.
@MainActor
final class HeaderTests: XCTestCase {
    private let title = "Claude Code", longTitle = "Fix the redirect after login that happens twice, and add a test for it"
    private let place = "~/work/projects/upaa/repo", branch = "main", words = "Question"
    /// As Claude Code 2.1.355 sent it with a question (OSC 7501).
    private let line = "answer: Which color do you want for the very long question that goes on and on so that the line "
        + "in the header has to be cut somewhere before the end of the window? (Red · Blue)"
    /// About what a window of the default size leaves for the line, and more than all of it takes.
    private let little: CGFloat = 400, plenty: CGFloat = 5000

    private func header(_ name: String? = nil, room: CGFloat, waiting: Bool = true) -> Header {
        let header = Header()
        header.room = room
        header.show(name: name ?? title, place: place, branch: branch, waiting: waiting ? (words, line) : nil)
        header.frame.size = header.fittingSize
        header.layoutSubtreeIfNeeded()
        return header
    }

    /// The label with the text, and how much of the text's width it shows, from 0 to 1.
    private func label(_ text: String, in header: Header) throws -> (view: NSTextField, shown: CGFloat) {
        let label = try header.label(text)
        return (label, min(1, (label.frame.width + 1) / label.intrinsicContentSize.width))
    }

    /// The toolbar measures it before the window shows its first tab (#516).
    func testItHasAWidthBeforeItIsFirstShown() {
        let header = Header()
        header.room = little
        XCTAssertGreaterThan(header.fittingSize.width, 0)
        XCTAssertGreaterThan(header.fittingSize.height, 0)
    }

    func testWhileClaudeWaitsThePlaceGivesWayBeforeClaudesLine() throws {
        let header = header(room: little)
        let line = try label(line, in: header), place = try label(place, in: header)
        XCTAssertGreaterThan(line.view.frame.width, place.view.frame.width)
        XCTAssertLessThan(place.shown, 1)
        XCTAssertGreaterThan(place.view.frame.width, 20, "a few letters of the place stay")
    }

    func testALongNameLeavesAFewLettersOfThePlace() throws { // #543
        let header = header(longTitle, room: little, waiting: false)
        XCTAssertLessThan(try label(longTitle, in: header).shown, 1)
        XCTAssertGreaterThan(try label(place, in: header).view.frame.width, 20)
        XCTAssertEqual(try label(branch, in: header).shown, 1)
    }

    func testWhileClaudeWaitsALongNameGivesWayBeforeClaudesLine() throws { // #543
        let header = header(longTitle, room: little)
        let name = try label(longTitle, in: header), place = try label(place, in: header), line = try label(line, in: header)
        XCTAssertLessThan(name.shown, 1)
        XCTAssertGreaterThan(place.view.frame.width, 20)
        for part in [name, line] { XCTAssertGreaterThan(part.view.frame.width, place.view.frame.width) }
        for whole in [branch, words] { XCTAssertEqual(try label(whole, in: header).shown, 1, whole) }
        // With no room for a few letters of each, the start of the name is what is left.
        let narrow = self.header(longTitle, room: 0)
        for gone in [self.place, self.line] {
            XCTAssertGreaterThan(try label(longTitle, in: narrow).view.frame.width, try label(gone, in: narrow).view.frame.width)
        }
    }

    func testALongLineIsCutToTheRoomAndTheRestOfTheWaitingStaysWhole() throws {
        for room in [little, 2 * little] {
            let header = header(room: room)
            XCTAssertEqual(header.frame.width, room, accuracy: 1)
            let line = try label(line, in: header)
            XCTAssertLessThan(line.shown, 1)
            XCTAssertLessThanOrEqual(line.view.convert(line.view.bounds, to: header).maxX, room)
            for whole in [title, branch, words] { XCTAssertEqual(try label(whole, in: header).shown, 1, "\(whole) in \(room)") }
        }
    }

    func testWithRoomEverythingShowsWhole() throws {
        let header = header(room: plenty)
        XCTAssertLessThan(header.frame.width, plenty)
        for whole in [title, place, branch, words, line] { XCTAssertEqual(try label(whole, in: header).shown, 1, whole) }
    }

    func testWithoutClaudeWaitingThePlaceGivesWayBeforeTheName() throws {
        XCTAssertEqual(try label(place, in: header(room: little, waiting: false)).shown, 1)
        // Enough for the name and the start and end of the place.
        let header = header(room: 0.6 * little, waiting: false)
        XCTAssertLessThan(try label(place, in: header).shown, 1)
        XCTAssertEqual(try label(title, in: header).shown, 1)
    }

    func testWhatChangesOnTheWayLeavesTheLineAsOneShownAtOnce() throws {
        typealias Shown = (name: String, place: String, branch: String?, waiting: (words: String, line: String)?)
        // Another name, then each part beside it, there and gone.
        let steps: [Shown] = [
            (title, place, branch, nil), (longTitle, place, branch, nil), (title, place, branch, (words, line)),
            (longTitle, place, branch, (words, line)), (longTitle, place, nil, (words, "")), (longTitle, "", nil, nil),
            (title, "", nil, nil), (title, place, branch, nil),
        ]
        for room in [little, plenty] {
            let used = Header()
            used.room = room
            for (at, step) in steps.enumerated() {
                let new = Header()
                new.room = room
                for header in [used, new] {
                    header.show(name: step.name, place: step.place, branch: step.branch, waiting: step.waiting)
                    header.frame.size = header.fittingSize
                    header.layoutSubtreeIfNeeded()
                }
                XCTAssertEqual(used.frame.size, new.frame.size, "step \(at) in \(room)")
                let parts = [step.name, step.place, step.branch, step.waiting?.words, step.waiting?.line]
                for part in parts.compactMap({ $0 }) where !part.isEmpty {
                    XCTAssertEqual(try label(part, in: used).view.frame, try label(part, in: new).view.frame, "\(part), step \(at) in \(room)")
                }
            }
        }
    }

    func testAPartShowsWholeUnderThePointerOnlyWhileItIsCutShort() throws {
        let waiting = header(room: little), narrow = header(room: 0, waiting: false), whole = header(room: plenty)
        for (header, part, cut) in [(waiting, title, false), (waiting, place, true), (waiting, line, true),
                                    (narrow, title, true), (whole, title, false), (whole, place, false), (whole, line, false)] {
            XCTAssertEqual(try header.label(part).expandsUnderThePointer, cut, "\(part) in \(header.room)")
        }
    }
}
