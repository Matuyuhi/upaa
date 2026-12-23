import XCTest
@testable import UpaaKit

/// Which way, and how many steps, the wheel or two fingers go.
final class WheelStepsTests: XCTestCase {
    /// A cell of 8 x 16 points.
    private let cell = CGSize(width: 8, height: 16)

    /// The steps of each movement in turn, as "columns,rows".
    private func turn(_ moves: [(CGFloat, CGFloat)], step: CGSize? = nil, sideways: Bool = true) -> [String] {
        var steps = WheelSteps()
        return moves.map { dx, dy in
            let turned = steps.turn(by: CGVector(dx: dx, dy: dy), step: step ?? cell, sideways: sideways)
            return "\(turned.columns),\(turned.rows)"
        }
    }

    func testLessThanAStepWaitsForTheRest() {
        XCTAssertEqual(turn([(0, 15), (0, 1), (0, -15), (0, -1)]), ["0,0", "0,1", "0,0", "0,-1"])
        XCTAssertEqual(turn([(7, 0), (1, 0), (-7, 0), (-1, 0)]), ["0,0", "1,0", "0,0", "-1,0"])
        XCTAssertEqual(turn([(0, 40), (0, 8), (-20, 0), (-4, 0)]), ["0,2", "0,1", "-2,0", "-1,0"])
    }

    func testFingersGoingUpAndDownDoNotAlsoGoSideways() {
        // They drift to one side, at times with nothing up or down in between.
        let drifting: [(CGFloat, CGFloat)] = (0..<20).flatMap { _ in [(3, 12), (2, 0)] }
        XCTAssertEqual(turn(drifting).filter { !$0.hasPrefix("0,") }, [])
        // The same the other way around.
        let sideways: [(CGFloat, CGFloat)] = (0..<20).flatMap { _ in [(12, 3), (0, 2)] }
        XCTAssertEqual(turn(sideways).filter { !$0.hasSuffix(",0") }, [])
        // As far one way as the other goes up and down.
        XCTAssertEqual(turn([(16, 16), (-16, 16)]), ["0,1", "0,1"])
    }

    func testTheWayCanChangeWhileTheFingersStayDown() {
        XCTAssertEqual(turn([(0, 16), (16, 1), (1, -16)]), ["0,1", "2,0", "0,-1"])
    }

    func testOnlyUpAndDownCountWhereNothingGoesSideways() {
        XCTAssertEqual(turn([(100, 0), (100, 8), (-100, 8)], sideways: false), ["0,0", "0,0", "0,1"])
    }

    func testAWheelGoesAsFarSidewaysAsUpAndDown() {
        // A wheel reports lines, which are two columns high here.
        let line = CGSize(width: cell.width / cell.height, height: 1)
        XCTAssertEqual(turn([(0, 1), (0, -3), (1, 0), (-3, 0)], step: line), ["0,1", "0,-3", "2,0", "-6,0"])
    }
}
