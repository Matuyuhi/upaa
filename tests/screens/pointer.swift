// Moves the pointer to the place on the screen, given as x and y, and clicks there with "click" after them, or with "drag"
// and another x and y drags what is there to that place. The modifier keys held at that moment count.
import CoreGraphics
import Foundation

func post(_ type: CGEventType, at place: CGPoint) {
    let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: place, mouseButton: .left)
    event?.flags = CGEventSource.flagsState(.combinedSessionState)
    event?.post(tap: .cghidEventTap)
    usleep(50_000)
}

let arguments = Array(CommandLine.arguments.dropFirst())
func place(_ index: Int) -> CGPoint { CGPoint(x: Double(arguments[index])!, y: Double(arguments[index + 1])!) }
let start = place(0), action = arguments.dropFirst(2).first
post(.mouseMoved, at: start)
if action == "click" || action == "drag" { post(.leftMouseDown, at: start) }
if action == "drag" {
    // On the way, as a hand does: the app under the pointer starts the drag only once it has moved.
    let end = place(3), steps = 20
    for step in 1...steps {
        let part = Double(step) / Double(steps)
        post(.leftMouseDragged, at: CGPoint(x: start.x + (end.x - start.x) * part, y: start.y + (end.y - start.y) * part))
    }
    post(.leftMouseUp, at: end)
} else if action == "click" {
    post(.leftMouseUp, at: start)
}
