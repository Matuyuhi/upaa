// Moves the pointer to the place on the screen, given as x and y, and clicks there with "click" after them.
import CoreGraphics
import Foundation

let place = CGPoint(x: Double(CommandLine.arguments[1])!, y: Double(CommandLine.arguments[2])!)
let clicks: [CGEventType] = CommandLine.arguments.dropFirst(3).first == "click" ? [.leftMouseDown, .leftMouseUp] : []
for type in [.mouseMoved] + clicks {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: place, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(50_000)
}
