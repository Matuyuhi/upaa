// differ <a.png> <b.png>: where two pictures of the same size differ, and the rows of both there, a character for each pixel
import AppKit
func pixels(_ path: String) -> (w: Int, h: Int, at: (Int, Int) -> Int) {
    let image = NSImage(contentsOfFile: path)!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let (w, h) = (image.width, image.height)
    var data = [UInt8](repeating: 0, count: w * h)
    let context = CGContext(data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
    context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let copy = data
    return (w, h, { Int(copy[$1 * w + $0]) })
}
let a = pixels(CommandLine.arguments[1]), b = pixels(CommandLine.arguments[2])
print("sizes \(a.w)x\(a.h) \(b.w)x\(b.h)")
var (left, top, right, bottom, count) = (Int.max, Int.max, -1, -1, 0)
for y in 0..<min(a.h, b.h) { for x in 0..<min(a.w, b.w) where abs(a.at(x, y) - b.at(x, y)) > 24 {
    count += 1; left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
} }
print("different \(count) in x \(left)...\(right) y \(top)...\(bottom)")
if count > 0 {
    for (name, picture) in [("A", a), ("B", b)] { for y in top...bottom {
        print("\(name) \(String(format: "%3d", y)) " + (left...right).map { x in let v = picture.at(x, y); return v > 170 ? "#" : v > 90 ? "+" : v > 60 ? "." : " " }.joined())
    } }
}
