// Prints what an app tells others of its text: told <pid>
import AppKit
let pid = pid_t(CommandLine.arguments[1])!, app = AXUIElementCreateApplication(pid)
setvbuf(stdout, nil, _IOLBF, 0)
var observer: AXObserver?
let heard: AXObserverCallbackWithInfo = { _, element, name, info, _ in
    var role: CFTypeRef?, range: CFTypeRef?
    AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &role)
    AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range)
    var at = CFRange()
    if let range { AXValueGetValue(range as! AXValue, .cfRange, &at) }
    let what = (info as NSDictionary).map { "\($0.key)=\(String(describing: $0.value).prefix(60))" }.sorted().joined(separator: " ")
    print("      tells: \(name) \(role as? String ?? "?") at \(at.location),\(at.length) \(what.replacingOccurrences(of: "\n", with: "|"))")
}
print("trusted \(AXIsProcessTrusted()), observer \(AXObserverCreateWithInfoCallback(pid, heard, &observer).rawValue)")
for name in [kAXValueChangedNotification, kAXSelectedTextChangedNotification, "AXSelectedRowsChanged", "AXSelectedColumnsChanged", kAXFocusedUIElementChangedNotification, "AXLayoutChanged", "AXAnnouncementRequested"] {
    AXObserverAddNotification(observer!, app, name as CFString, nil)
}
CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(observer!), .defaultMode)
CFRunLoopRun()
