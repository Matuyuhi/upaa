// The color at a point of each frame of a recording, equal ones in a row counted.
import AVFoundation
import CoreVideo
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
let track = asset.tracks(withMediaType: .video)[0]
let reader = try! AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
reader.add(output); reader.startReading()
var runs: [(String, Int, Double)] = []
while let sample = output.copyNextSampleBuffer() {
    guard let image = CMSampleBufferGetImageBuffer(sample) else { continue }
    CVPixelBufferLockBaseAddress(image, .readOnly)
    let w = CVPixelBufferGetWidth(image), h = CVPixelBufferGetHeight(image), row = CVPixelBufferGetBytesPerRow(image)
    let p = CVPixelBufferGetBaseAddress(image)!.assumingMemoryBound(to: UInt8.self) + (h * 6 / 10) * row + (w * 6 / 10) * 4
    let (b, g, r) = (Int(p[0]), Int(p[1]), Int(p[2]))
    CVPixelBufferUnlockBaseAddress(image, .readOnly)
    let name = r > 110 && g < 90 ? "red" : g > 90 && r < 90 ? "green" : "other(\(r),\(g),\(b))"
    let at = CMSampleBufferGetPresentationTimeStamp(sample).seconds
    if runs.last?.0 == name { runs[runs.count - 1].1 += 1 } else { runs.append((name, 1, at)) }
}
print("COLORS", CommandLine.arguments[2], runs.map { "\($0.0)x\($0.1)@\(String(format: "%.3f", $0.2))" }.joined(separator: " "))
