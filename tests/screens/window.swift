// Prints the id of the window owned by the given process, to photograph that window alone.
// With "wait", it first waits up to 15 seconds for the window to show, for a launch to go on as soon as it has,
// and fails if none shows, so a launch with no window stops the step instead of passing a later check.
import CoreGraphics
import Foundation
let pid = Int(CommandLine.arguments[1])!
for _ in 0..<(CommandLine.arguments.count > 2 ? 150 : 1) {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    if let id = windows.first(where: { $0["kCGWindowOwnerPID"] as? Int == pid && $0["kCGWindowLayer"] as? Int == 0 })?["kCGWindowNumber"] {
        print(id)
        exit(0)
    }
    usleep(100_000)
}
if CommandLine.arguments.count > 2 {
    FileHandle.standardError.write("upaa (pid \(pid)) showed no window\n".data(using: .utf8)!)
    exit(1)
}
