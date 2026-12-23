import Foundation

/// Turns the movement of the wheel, or of two fingers, into whole steps: rows up or down, or columns sideways. Up and
/// left (toward older output and the start of a line) are positive, as AppKit gives the movement.
struct WheelSteps {
    /// The movement not turned into a step yet, in steps, since trackpads move by less than one at a time.
    private var pending = CGVector.zero

    /// The whole steps after moving by delta, where step is what one takes. Only one of the two is ever not 0.
    /// With sideways, the movement counts along the way it goes most, and a step that way drops what is pending the
    /// other way, so that fingers going up and down do not push a wide line sideways too. Without, only up and down count.
    mutating func turn(by delta: CGVector, step: CGSize, sideways: Bool) -> (columns: Int, rows: Int) {
        if sideways, abs(delta.dx) > abs(delta.dy) {
            pending.dx += delta.dx / step.width
            let columns = pending.dx.rounded(.towardZero)
            guard columns != 0 else { return (0, 0) }
            pending = CGVector(dx: pending.dx - columns, dy: 0)
            return (Int(columns), 0)
        }
        pending.dy += delta.dy / step.height
        let rows = pending.dy.rounded(.towardZero)
        guard rows != 0 else { return (0, 0) }
        pending = CGVector(dx: 0, dy: pending.dy - rows)
        return (0, Int(rows))
    }
}
