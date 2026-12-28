// One time only (#741): the strong colors of a picture, for every row of text: colors.swift <png> <row height> <top>.
import CoreGraphics
import Foundation
import ImageIO
let arguments = CommandLine.arguments
let source = CGImageSourceCreateWithURL(URL(fileURLWithPath: arguments[1]) as CFURL, nil)!
let image = CGImageSourceCreateImageAtIndex(source, 0, nil)!
let height = Int(arguments[2])!, top = Int(arguments[3])!
var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
print("\(image.width)x\(image.height)")
for row in 0..<(image.height - top) / height {
    var counts: [String: Int] = [:]
    for y in top + row * height..<top + (row + 1) * height {
        for x in 0..<image.width {
            let i = (y * image.width + x) * 4, color = pixels[i..<i + 3].map { Int($0) }
            if color.max()! - color.min()! > 60 { counts["\(color[0]);\(color[1]);\(color[2])", default: 0] += 1 }
        }
    }
    let most = counts.sorted { $0.value > $1.value }.prefix(3).map { "\($0.key) x\($0.value)" }
    if !most.isEmpty { print("row \(row): \(most.joined(separator: ", "))") }
}
