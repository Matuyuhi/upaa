// TEMPORARY: prints each change of the app in front, and each launch and end of an app.
import AppKit
let time = DateFormatter()
time.dateFormat = "HH:mm:ss.SSS"
func say(_ text: String) { print(time.string(from: Date()), text); fflush(stdout) }
func name(_ app: NSRunningApplication?) -> String { app.map { "\($0.localizedName ?? "?")(\($0.processIdentifier))" } ?? "none" }
let kinds: [(NSNotification.Name, String)] = [
    (NSWorkspace.didActivateApplicationNotification, "activated"), (NSWorkspace.didDeactivateApplicationNotification, "deactivated"),
    (NSWorkspace.didLaunchApplicationNotification, "launched"), (NSWorkspace.didTerminateApplicationNotification, "ended"),
]
for (kind, word) in kinds {
    NSWorkspace.shared.notificationCenter.addObserver(forName: kind, object: nil, queue: .main) {
        say("\(word) \(name($0.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication))")
    }
}
var last = ""
Timer.scheduledTimer(withTimeInterval: 0.005, repeats: true) { _ in
    let now = name(NSWorkspace.shared.frontmostApplication)
    if now != last { say("FRONT \(now)"); last = now }
}
RunLoop.main.run()
