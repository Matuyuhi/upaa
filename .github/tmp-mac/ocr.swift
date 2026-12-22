// ocr <png>: the text in a picture, one line each with where it is (percent from the top left)
import AppKit
import Vision
let image = NSImage(contentsOfFile: CommandLine.arguments[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.recognitionLanguages = ["ja-JP", "en-US"]
request.usesLanguageCorrection = false
if let stages = try? request.supportedComputeStageDevices {
    for (stage, devices) in stages {
        if let cpu = devices.first(where: { if case .cpu = $0 { return true } else { return false } }) { request.setComputeDevice(cpu, for: stage) }
    }
}
do { try VNImageRequestHandler(cgImage: image).perform([request]) } catch { print("ocr failed: \(error)") }
print("picture \(image.width)x\(image.height)")
for r in (request.results ?? []).sorted(by: { $0.boundingBox.maxY > $1.boundingBox.maxY }) {
    let b = r.boundingBox
    print("  [\(Int(b.minX * 100)),\(Int((1 - b.maxY) * 100))] \(r.topCandidates(1).first?.string ?? "")")
}
