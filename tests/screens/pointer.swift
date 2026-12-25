// Moves the pointer to the place on the screen, given as x and y, and clicks there with "click" after them. The
// modifier keys held at that moment count.
import CoreGraphics
import Foundation

let place = CGPoint(x: Double(CommandLine.arguments[1])!, y: Double(CommandLine.arguments[2])!)
let clicks: [CGEventType] = CommandLine.arguments.dropFirst(3).first == "click" ? [.leftMouseDown, .leftMouseUp] : []
for type in [.mouseMoved] + clicks {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: place, mouseButton: .left)
    event?.flags = CGEventSource.flagsState(.combinedSessionState)
    event?.post(tap: .cghidEventTap)
    usleep(50_000)
}
