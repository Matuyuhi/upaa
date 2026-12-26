import XCTest
@testable import UpaaKit

/// Places in what a pane shows, as VoiceOver asks for them.
final class ScreenTextTests: XCTestCase {
    /// Four columns: a command, a wide character with an emoji, an empty row, a line that wraps, and two rows with nothing. The
    /// cursor is after the text.
    private let screen = ScreenText(
        text: "ls\nあ👍\n\nabcdef",
        starts: [0, 1, 2, 2, 3, 3, 4, 4, 7, 7, 7, 7, 8, 9, 10, 11, 12, 13, 14, 14, 14, 14, 14, 14, 14, 14, 14, 14],
        cols: 4, rows: 5, selection: NSRange(location: 14, length: 0))
    private let empty = ScreenText.empty

    func testARowHasItsPartOfTheTextWithTheLineEnd() {
        let rows = (-1...5).map { screen.string(in: screen.range(ofRow: $0)) }
        XCTAssertEqual(rows, ["", "ls\n", "あ👍\n", "\n", "abcd", "ef", ""])
    }

    func testAPlaceIsInTheRowThatShowsIt() {
        XCTAssertEqual([-1, 0, 2, 3, 6, 7, 8, 11, 12, 14, 99].map { screen.row(at: $0) }, [0, 0, 0, 1, 1, 2, 3, 3, 4, 4, 4])
        XCTAssertEqual(empty.row(at: 0), 0)
    }

    func testACharacterIsWholeWhicheverOfItsPartsOrCellsIsAskedFor() {
        XCTAssertEqual([4, 5].map { screen.string(in: screen.character(at: $0)) }, ["👍", "👍"])
        XCTAssertEqual([0, 1, 2, 3].map { screen.string(in: screen.character(col: $0, row: 1)) }, ["あ", "あ", "👍", "👍"])
        // After a row's text, in a row with nothing, and past each edge.
        XCTAssertEqual([(3, 0), (0, 6), (-1, -1), (9, 3), (0, 9)].map { screen.string(in: screen.character(col: $0.0, row: $0.1)) },
                       ["\n", "", "l", "d", ""])
        XCTAssertEqual(empty.character(col: 0, row: 0), NSRange(location: 0, length: 0))
    }

    func testARangeTakesTheCellsOfItsCharacters() {
        func cells(_ location: Int, _ length: Int) -> [Int]? {
            screen.cells(of: NSRange(location: location, length: length)).map {
                [$0.cols.lowerBound, $0.cols.upperBound, $0.rows.lowerBound, $0.rows.upperBound]
            }
        }
        XCTAssertEqual(cells(0, 2), [0, 1, 0, 0])
        XCTAssertEqual(cells(3, 1), [0, 1, 1, 1])
        XCTAssertEqual(cells(4, 2), [2, 3, 1, 1])
        // Over two rows, the whole width.
        XCTAssertEqual(cells(10, 3), [0, 3, 3, 4])
        // The cursor's cell, after the text.
        XCTAssertEqual(cells(14, 0), [2, 2, 4, 4])
        XCTAssertNil(empty.cells(of: NSRange(location: 0, length: 1)))
    }

    /// Another app may still ask for a place in a longer screen from before, or for any number.
    func testARangeThatIsNotInTheTextIsCutToIt() {
        let ranges = [NSRange(location: 12, length: 99), NSRange(location: 99, length: 1), NSRange(location: NSNotFound, length: 1),
                      NSRange(location: -1, length: 1), NSRange(location: 0, length: Int.max)]
        XCTAssertEqual(ranges.map { screen.string(in: $0) }, ["ef", "", "", "l", screen.text])
        XCTAssertEqual(screen.cells(of: NSRange(location: NSNotFound, length: Int.max))?.rows, 4...4)
    }

    func testVoiceOverIsToldOfTheCursorThenTheTextAndOnlyOfWhatChanged() {
        func showing(_ text: String, cursor: Int) -> ScreenText {
            ScreenText(text: text, starts: [], cols: 0, rows: 0, selection: NSRange(location: cursor, length: 0))
        }
        let before = showing("% l", cursor: 3)
        XCTAssertEqual(showing("% ls", cursor: 4).changes(since: before), [.selectedTextChanged, .valueChanged])
        XCTAssertEqual(showing("% l", cursor: 2).changes(since: before), [.selectedTextChanged])
        XCTAssertEqual(showing("$ l", cursor: 3).changes(since: before), [.valueChanged])
        XCTAssertEqual(before.changes(since: before), [])
        XCTAssertEqual(before.changes(since: nil), [.selectedTextChanged, .valueChanged])
    }
}
