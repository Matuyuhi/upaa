// Prints where the largest window owned by the given process is (the terminal's, not a popover's, which is on
// the same layer), as screencapture -R takes it, for a shot that has to show a popover over the window.
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
let frames = windows.filter { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 0 }
    .compactMap { $0["kCGWindowBounds"] as? [String: Double] }
if let bounds = frames.max(by: { ($0["Width"] ?? 0) * ($0["Height"] ?? 0) < ($1["Width"] ?? 0) * ($1["Height"] ?? 0) }) {
    print(["X", "Y", "Width", "Height"].map { String(Int(bounds[$0] ?? 0)) }.joined(separator: ","))
}
