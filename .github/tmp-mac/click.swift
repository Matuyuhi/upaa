// click <x> <y> [shift|command]
import CoreGraphics
import Foundation
let a = CommandLine.arguments, p = CGPoint(x: Double(a[1])!, y: Double(a[2])!)
let flags: CGEventFlags = a.count > 3 ? (a[3] == "shift" ? .maskShift : .maskCommand) : []
for type in [CGEventType.mouseMoved, .leftMouseDown, .leftMouseUp] {
    let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
    e?.flags = flags; e?.post(tap: .cghidEventTap); usleep(80_000)
}
