import AppKit
@testable import UpaaKit

extension TerminalView {
    /// The place in the window of a column, 0.5 for the middle of the first, on a row counted from 0.
    func place(column: CGFloat, row: Int = 0) -> NSPoint {
        let cell = renderer.cellSize, padding = renderer.padding
        let x = CGFloat(padding.horizontal) + column * CGFloat(cell.width)
        let y = CGFloat(padding.top) + (CGFloat(row) + 0.5) * CGFloat(cell.height)
        return convert(NSPoint(x: x / scale, y: bounds.height - y / scale), to: nil)
    }
}
