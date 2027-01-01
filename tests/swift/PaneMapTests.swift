import AppKit
import XCTest
@testable import UpaaKit

/// The small map of a tab's panes in a menu.
final class PaneMapTests: XCTestCase {
    private static let scale = 4

    func testOnlyThePaneThatItIsForIsFilled() throws {
        let left = NSRect(x: 30, y: 20, width: 500, height: 600)
        func right(_ y: CGFloat, height: CGFloat) -> NSRect { NSRect(x: 531, y: y, width: 499, height: height) }
        let tabs: [[NSRect]] = [
            [left], [left, right(20, height: 600)], [left, right(321, height: 299), right(20, height: 300)],
            [left, right(421, height: 199), right(221, height: 199), right(20, height: 200)],
            // The right half split both ways.
            [left, NSRect(x: 531, y: 321, width: 249, height: 299), NSRect(x: 781, y: 321, width: 249, height: 299), right(20, height: 300)],
        ]
        for frames in tabs {
            let tab = frames.reduce(left) { $0.union($1) }
            for (index, marked) in frames.enumerated() {
                let picture = try picture(of: PaneMap.image(of: frames, marking: marked))
                let filled = frames.map { frame in
                    // The picture's rows go down.
                    let x = (frame.midX - tab.minX) / tab.width * CGFloat(picture.pixelsWide)
                    let y = (tab.maxY - frame.midY) / tab.height * CGFloat(picture.pixelsHigh)
                    return picture.colorAt(x: Int(x), y: Int(y))?.alphaComponent == 1
                }
                XCTAssertEqual(filled, frames.indices.map { $0 == index }, "pane \(index) of \(frames)")
            }
        }
        XCTAssertTrue(PaneMap.image(of: [left], marking: left).isTemplate, "the menu gives it its color")
    }

    private func picture(of image: NSImage) throws -> NSBitmapImageRep {
        let picture = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * Self.scale, pixelsHigh: Int(image.size.height) * Self.scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: picture)
        image.draw(in: NSRect(x: 0, y: 0, width: picture.pixelsWide, height: picture.pixelsHigh))
        return picture
    }
}
