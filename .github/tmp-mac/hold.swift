// TEMPORARY: a key held down: pressed, repeated five times and released, as a keyboard does.
import CoreGraphics
import Foundation
let code = CGKeyCode(CommandLine.arguments[1])!
let source = CGEventSource(stateID: .hidSystemState)
for n in 0...5 {
    let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true)!
    if n > 0 { event.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
    event.post(tap: .cghidEventTap)
    usleep(n == 0 ? 500_000 : 60_000)
}
CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: false)!.post(tap: .cghidEventTap)
usleep(100_000)
