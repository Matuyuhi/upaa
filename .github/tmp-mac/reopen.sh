TOOLS="ax ocr"; . .github/tmp-mac/lib.sh
login /bin/zsh; stand_in
defaults delete com.matuyuhi.upaa 2>/dev/null
python3 - "$W" <<'P'
import json, plistlib, sys
w = sys.argv[1]
def entry(n, cwd, tab, places):
    e = {"cwd": cwd, "tab": tab, "places": json.dumps([dict(vertical=v, index=i, share=s) for v, i, s in places])}
    if n: e["session"] = "%s-%s-4%s-8%s-%s" % (n * 8, n * 4, n * 3, n * 3, n * 12)
    return e
panes = [entry("1", w + "/repo", "x", [(True, 0, 0.65)]), entry(None, "/usr", "x", [(True, 1, 0.35)]),
         entry("2", w + "/repo", "y", [(True, 0, 0.5)]), entry("3", w + "/repo", "y", [(True, 1, 0.5)])]
plistlib.dump({"claude-sessions": panes}, open(w + "/seed.plist", "wb"))
P
defaults import com.matuyuhi.upaa "$W/seed.plist"
cat > "$W/frames.swift" <<'S'
// Pictures of a window as fast as they come, each kept small in memory; then prints how each differs from the one
// before it and how much of it is one flat color, so a flash shows as a frame that differs from both its neighbours.
import AppKit
import ScreenCaptureKit
let id = CGWindowID(CommandLine.arguments[1])!, seconds = Double(CommandLine.arguments[2])!
let w = 200, h = 125
final class Out: NSObject, SCStreamOutput {
    var frames: [(Double, [UInt8])] = []
    func stream(_ s: SCStream, didOutputSampleBuffer b: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let p = b.imageBuffer else { return }
        CVPixelBufferLockBaseAddress(p, .readOnly); defer { CVPixelBufferUnlockBaseAddress(p, .readOnly) }
        let row = CVPixelBufferGetBytesPerRow(p), base = CVPixelBufferGetBaseAddress(p)!.assumingMemoryBound(to: UInt8.self)
        var px = [UInt8](); px.reserveCapacity(w * h * 3)
        for y in 0..<CVPixelBufferGetHeight(p) { for x in 0..<CVPixelBufferGetWidth(p) { let o = y * row + x * 4; px += [base[o + 2], base[o + 1], base[o]] } }
        frames.append((CMSampleBufferGetPresentationTimeStamp(b).seconds, px))
    }
}
_ = NSApplication.shared
print("main display \(CGMainDisplayID())")
let out = Out()
/// A frame as letters by lightness, to see what it shows.
func sketch(_ f: [UInt8]) {
    let ramp = Array(" .:-=+*#%@")
    for y in stride(from: 0, to: h, by: 5) {
        print("  |" + stride(from: 0, to: w, by: 2).map { x -> String in
            let o = (y * w + x) * 3
            return String(ramp[min(9, (Int(f[o]) + Int(f[o + 1]) + Int(f[o + 2])) * 10 / 766)])
        }.joined())
    }
}
let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
let config = SCStreamConfiguration(); config.width = w; config.height = h; config.minimumFrameInterval = CMTime(value: 1, timescale: 60); config.pixelFormat = kCVPixelFormatType_32BGRA; config.showsCursor = false
let stream = SCStream(filter: SCContentFilter(desktopIndependentWindow: content.windows.first { $0.windowID == id }!), configuration: config, delegate: nil)
try stream.addStreamOutput(out, type: .screen, sampleHandlerQueue: DispatchQueue(label: "frames"))
try await stream.startCapture()
FileManager.default.createFile(atPath: CommandLine.arguments[3], contents: nil)
try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
try await stream.stopCapture()
func diff(_ a: [UInt8], _ b: [UInt8]) -> Double { var s = 0; for i in 0..<min(a.count, b.count) { s += abs(Int(a[i]) - Int(b[i])) }; return Double(s) / Double(max(1, min(a.count, b.count))) }
print("frames \(out.frames.count)")
guard let first = out.frames.first, let end = out.frames.last else { exit(0) }
for i in 1..<max(1, out.frames.count) {
    let (t, f) = out.frames[i]
    let before = diff(out.frames[i - 1].1, f)
    let mean = Double(f.reduce(0) { $0 + Int($1) }) / Double(f.count)
    if before > 0.05 { print(String(format: "%.3f change %.2f from-start %.2f to-end %.2f mean %.1f", t - first.0, before, diff(first.1, f), diff(end.1, f), mean)) }
    if before > 1.5 { print("  before:"); sketch(out.frames[i - 1].1); print("  after:"); sketch(f) }
}
S
swiftc -O -o "$W/bin/frames" "$W/frames.swift" 2>&1 | grep error
start; sleep 3; echo 'mascot = false' > "$W/config/upaa/config"; sleep 2
"$W/bin/ax" dump "$pid" > "$W/before"
"$W/bin/frames" "$id" 22 "$W/ready" > "$W/frames.txt" & rec=$!
for _ in $(seq 100); do [ -e "$W/ready" ] && break; sleep 0.1; done; sleep 1
say "press the toolbar's button"
osascript -e "tell application \"System Events\" to tell (first process whose unix id is $pid)" -e "repeat with b in (get entire contents of window 1)" -e "try" -e "if role of b is \"AXButton\" then log (description of b & \" / \" & name of b & \" / \" & help of b)" -e "end try" -e "end repeat" -e "end tell" 2>&1 | head -20
menu File "Reopen Claude Sessions from Last Time"
sleep 2; "$W/bin/ax" dump "$pid" | grep -vE "ScrollBar|Splitter$" | cut -c1-200 | head -60; screencapture -x -o -l "$id" "$W/a.png"; "$W/bin/ocr" "$W/a.png"
sleep 14; screencapture -x -o -l "$id" "$W/b.png"; "$W/bin/ocr" "$W/b.png"
wait $rec; cat "$W/frames.txt" | head -420
stop
