import XCTest
@testable import UpaaKit

/// What is said of the programs that closing ends.
final class EndingAlertTests: XCTestCase {
    func testEachProgramIsNamedOnceInTheOrderOfThePanes() {
        let names = ListFormatter.localizedString(byJoining: ["vim", "top"])
        XCTAssertEqual(EndingAlert.words(for: ["vim", "", "top", "vim"]), "\(names) is running. Closing will end it.")
    }

    /// Such as one that has ended since it was found.
    func testProgramsWithoutANameAreStillSaidToRun() {
        XCTAssertEqual(EndingAlert.words(for: ["", ""]), "A program is running. Closing will end it.")
    }
}
