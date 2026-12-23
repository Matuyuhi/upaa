// Prints where the window with the given id is, as screencapture -R takes it.
import CoreGraphics
let id = CGWindowID(CommandLine.arguments[1])!
let windows = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]] ?? []
if let bounds = windows.first?["kCGWindowBounds"] as? [String: Double] {
    print(["X", "Y", "Width", "Height"].map { String(Int(bounds[$0] ?? 0)) }.joined(separator: ","))
}
