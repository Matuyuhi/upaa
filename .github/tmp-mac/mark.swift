// TEMPORARY: the shape of the first orange thing in a picture, in letters: # orange, . not.
import AppKit
let image = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!
func isOrange(_ x: Int, _ y: Int) -> Bool {
    guard let c = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
    return c.redComponent > 0.45 && c.redComponent - c.blueComponent > 0.3
}
let columns = (0..<image.pixelsWide).map { x in (0..<image.pixelsHigh).contains { isOrange(x, $0) } }
guard let first = columns.firstIndex(of: true) else { print("REL mark: nothing orange"); exit(0) }
let end = columns[first...].firstIndex(of: false) ?? image.pixelsWide
let rows = (0..<image.pixelsHigh).filter { y in (first..<end).contains { isOrange($0, y) } }
print("REL mark: \(image.pixelsWide)x\(image.pixelsHigh), at x \(first)..<\(end), y \(rows.first!)...\(rows.last!)")
for y in rows.first!...rows.last! { print("REL mark " + (first..<end).map { isOrange($0, y) ? "#" : "." }.joined()) }
