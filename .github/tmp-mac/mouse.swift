// TEMPORARY: moves the pointer in steps to the place and clicks there, as a hand does: $3 times, each click with its number.
import CoreGraphics
import Foundation
let a = CommandLine.arguments
let place = CGPoint(x: Double(a[1])!, y: Double(a[2])!), count = Int(a[3])!
let source = CGEventSource(stateID: .hidSystemState)
func post(_ type: CGEventType, _ at: CGPoint, _ number: Int = 0) {
    let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: at, mouseButton: .left)!
    if number > 0 { event.setIntegerValueField(.mouseEventClickState, value: Int64(number)) }
    event.post(tap: .cghidEventTap)
    usleep(40_000)
}
for step in stride(from: 5.0, through: 0, by: -1) { post(.mouseMoved, CGPoint(x: place.x + step * 3, y: place.y + step)) }
usleep(300_000)
if count > 0 { for number in 1...count { post(.leftMouseDown, place, number); post(.leftMouseUp, place, number) } }
