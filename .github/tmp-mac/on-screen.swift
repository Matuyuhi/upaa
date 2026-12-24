// TEMPORARY: every window on the screen, from the front.
import CoreGraphics
for w in CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? [] {
    let b = w["kCGWindowBounds"] as? [String: Any] ?? [:]
    print("WIN", w["kCGWindowOwnerName"] ?? "?", w["kCGWindowOwnerPID"] ?? "?", "layer", w["kCGWindowLayer"] ?? "?", b["X"] ?? "", b["Y"] ?? "", b["Width"] ?? "", b["Height"] ?? "")
}
