// Puts the pointer on a text of the header and waits until the app shows it whole, in a wider window of its own over it:
// whole-text <pid> <text>. With "leave" after them, takes the pointer off it and waits until that window is gone. Fails
// when it does not come to that in time.
import ApplicationServices
import Foundation

let pid = pid_t(CommandLine.arguments[1])!, text = CommandLine.arguments[2]
let leaves = CommandLine.arguments.dropFirst(3).first == "leave"

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

/// Where the text is on the screen, each time it is among the element and those in it.
func textFrames(in element: AXUIElement) -> [CGRect] {
    if attribute(element, kAXRoleAttribute) as? String == kAXStaticTextRole, attribute(element, kAXValueAttribute) as? String == text {
        var origin = CGPoint.zero, size = CGSize.zero
        guard let position = attribute(element, kAXPositionAttribute), let extent = attribute(element, kAXSizeAttribute),
              AXValueGetValue(position as! AXValue, .cgPoint, &origin), AXValueGetValue(extent as! AXValue, .cgSize, &size)
        else { return [] }
        return [CGRect(origin: origin, size: size)]
    }
    return (attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).flatMap { textFrames(in: $0) }
}

/// The header's is the highest: the tab list has the name too.
func headerFrame() -> CGRect? { textFrames(in: AXUIElementCreateApplication(pid)).min { $0.minY < $1.minY } }

/// Whether a window of the app over its main one holds the point and is wider than the text's place.
func showsWhole(at point: CGPoint, over place: CGRect) -> Bool {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains { window in
        guard window[kCGWindowOwnerPID as String] as? pid_t == pid, window[kCGWindowLayer as String] as? Int != 0,
              let bounds = window[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary)
        else { return false }
        return frame.contains(point) && frame.width > place.width
    }
}

/// What the closure finds within 10 seconds.
func found<Value>(_ find: () -> Value?) -> Value? {
    for _ in 0..<100 {
        if let value = find() { return value }
        usleep(100_000)
    }
    return nil
}

func fail(_ reason: String) -> Never {
    print(reason)
    exit(1)
}

guard let place = found(headerFrame) else { fail("the window has no text \(text)") }
let on = CGPoint(x: place.midX, y: place.midY)
/// Far enough below the text to be off it, in the terminal.
let off = CGPoint(x: on.x, y: on.y + 200)
CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: leaves ? off : on, mouseButton: .left)?.post(tap: .cghidEventTap)
if found({ showsWhole(at: on, over: place) != leaves ? true : nil }) == nil {
    fail(leaves ? "the text still shows whole" : "the text, \(Int(place.width)) points wide, does not show whole")
}
