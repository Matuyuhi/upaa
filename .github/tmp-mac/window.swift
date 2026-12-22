import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!
for _ in 0..<150 {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    if let id = windows.first(where: { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowNumber"] { print(id); exit(0) }
    usleep(100_000)
}
exit(1)
