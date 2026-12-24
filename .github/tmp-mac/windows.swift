// Every window on the screen: owner, layer and place.
import CoreGraphics
for w in CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? [] {
    let b = w["kCGWindowBounds"] as? [String: Double] ?? [:]
    print(w["kCGWindowOwnerName"] ?? "?", w["kCGWindowOwnerPID"] ?? 0, "layer", w["kCGWindowLayer"] ?? 0, ["X", "Y", "Width", "Height"].map { String(Int(b[$0] ?? -1)) }.joined(separator: " "))
}
