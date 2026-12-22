// Reads the keys of every app, as a text expander does: a listen-only event tap and a global monitor. Prints each key.
import AppKit
setvbuf(stdout, nil, _IOLBF, 0)
print("may listen:", CGPreflightListenEventAccess(), "asked:", CGRequestListenEventAccess())
let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                            eventsOfInterest: CGEventMask(1 << CGEventType.keyDown.rawValue), callback: { _, type, event, _ in
    if type == .keyDown { print("tap key \(event.getIntegerValueField(.keyboardEventKeycode))") } else { print("tap event \(type.rawValue)") }
    return Unmanaged.passUnretained(event)
}, userInfo: nil)
print("tap made:", tap != nil)
if let tap { CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes) }
let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { print("monitor key \($0.keyCode)") }
app.run()
