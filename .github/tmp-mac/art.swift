// art <png> <x> <y> <w> <h>: a part of a picture as letters, dark on light or light on dark, two rows in one
import AppKit
let a = CommandLine.arguments
let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: a[1])))!
let (x0, y0, w, h) = (Int(a[2])!, Int(a[3])!, Int(a[4])!, Int(a[5])!)
func light(_ x: Int, _ y: Int) -> Double { rep.colorAt(x: x, y: y).flatMap { $0.usingColorSpace(.deviceRGB) }.map { Double($0.redComponent + $0.greenComponent + $0.blueComponent) / 3 } ?? 0 }
let back = light(x0 + w - 2, y0 + 2)
for y in stride(from: y0, to: y0 + h, by: 2) {
    var row = ""
    for x in x0..<(x0 + w) {
        let (u, d) = (abs(light(x, y) - back) > 0.25, abs(light(x, y + 1) - back) > 0.25)
        row += u && d ? "█" : u ? "▀" : d ? "▄" : " "
    }
    while row.hasSuffix(" ") { row.removeLast() }
    print("|" + row)
}
