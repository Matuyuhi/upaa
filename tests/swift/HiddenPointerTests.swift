import XCTest
@testable import UpaaKit

/// When typing asks macOS to hide the pointer (#752).
final class HiddenPointerTests: XCTestCase {
    private let place = CGPoint(x: 10, y: 20)

    func testTypingHidesThePointerOnceEachTimeItHasMoved() {
        var pointer = HiddenPointer()
        let moved = CGPoint(x: place.x + 1, y: place.y)
        let asked = [place, place, moved, moved, place].map { pointer.hide(at: $0) }
        XCTAssertEqual(asked, [true, false, true, false, true])
    }

    func testThePointerIsHiddenAgainOnceThePaneHasTheKeyboardBack() {
        var pointer = HiddenPointer()
        _ = pointer.hide(at: place)
        pointer.forget()
        XCTAssertTrue(pointer.hide(at: place))
    }
}
