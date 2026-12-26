// Only for a look at #717, to be taken out: heading.swift with a pause of upaa.
// Uses the mouse on a project's heading in the tab list: heading.swift <pid> <name> [<other name>]
// Clicks the heading, or drags it onto the other one. Its place on the screen is that of its disclosure triangle, whose
// accessibility label is the project's name.
import ApplicationServices
import Foundation

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

/// The middle of the first triangle with the label, among the element and those in it.
func triangle(_ label: String, in element: AXUIElement) -> CGPoint? {
    if attribute(element, kAXRoleAttribute) as? String == kAXDisclosureTriangleRole,
       attribute(element, kAXDescriptionAttribute) as? String == label {
        var place = CGPoint.zero, size = CGSize.zero
        guard let position = attribute(element, kAXPositionAttribute), let extent = attribute(element, kAXSizeAttribute),
              AXValueGetValue(position as! AXValue, .cgPoint, &place), AXValueGetValue(extent as! AXValue, .cgSize, &size)
        else { return nil }
        return CGPoint(x: place.x + size.width / 2, y: place.y + size.height / 2)
    }
    return (attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []).lazy.compactMap { triangle(label, in: $0) }.first
}

func post(_ type: CGEventType, at point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(20_000)
}

/// Right of the triangle, on the heading's name.
let nameOffset: CGFloat = 20
let arguments = CommandLine.arguments
let app = AXUIElementCreateApplication(pid_t(arguments[1])!)
let places = arguments[2...].map { name -> CGPoint in
    guard let middle = triangle(name, in: app) else {
        print("no heading \(name)")
        exit(1)
    }
    return CGPoint(x: middle.x + nameOffset, y: middle.y)
}
let start = places[0], end = places[places.count - 1]
// upaa stands still from the press on for so many moves, as when it is busy.
let held = Int(ProcessInfo.processInfo.environment["HELD"] ?? "") ?? 0
let pid = pid_t(arguments[1])!
post(.mouseMoved, at: start)
if held > 0 { kill(pid, SIGSTOP) }
post(.leftMouseDown, at: start)
let steps = start == end ? 0 : 20
for step in 0..<steps {
    if held > 0, step == held { kill(pid, SIGCONT) }
    let share = CGFloat(step + 1) / CGFloat(steps)
    post(.leftMouseDragged, at: CGPoint(x: start.x, y: start.y + (end.y - start.y) * share))
}
post(.leftMouseUp, at: end)
if held > 0 { kill(pid, SIGCONT) }
let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
print("the Mac has the button \(pressed ? "down" : "up"), the pointer at \(CGEvent(source: nil)?.location ?? .zero), wanted \(end)")
