// Prints where each window of the given process is and its size, front to back, one per line. With "above", those over
// ordinary windows instead, as an input method's candidates are.
import CoreGraphics
let pid = Int(CommandLine.arguments[1])!
let above = CommandLine.arguments.count > 2
let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
for window in windows where window["kCGWindowOwnerPID"] as? Int == pid && (window["kCGWindowLayer"] as? Int != 0) == above {
    let bounds = window["kCGWindowBounds"] as? [String: Double] ?? [:]
    print(["X", "Y", "Width", "Height"].map { String(Int(bounds[$0] ?? -1)) }.joined(separator: " "))
}
