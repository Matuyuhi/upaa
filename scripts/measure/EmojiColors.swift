// Only for one run on a pull request (#697), taken out again: how many of a picture's pixels have a strong color, by hue.
import AppKit
let image = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1])))!
let names = ["red", "yellow", "green", "blue"]
var counts = [0, 0, 0, 0]
for y in 0..<image.pixelsHigh {
    for x in 0..<image.pixelsWide {
        guard let color = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), color.saturationComponent > 0.6, color.brightnessComponent > 0.5 else { continue }
        switch color.hueComponent * 360 {
        case ..<20, 340...: counts[0] += 1
        case 40..<65: counts[1] += 1
        case 80..<160: counts[2] += 1
        case 190..<250: counts[3] += 1
        default: break
        }
    }
}
print(zip(names, counts).map { "\($0) \($1)" }.joined(separator: "\n"))
