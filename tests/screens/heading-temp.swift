// Only for a look at #717, to be taken out.
// post <x> <y1> <y2>: the drag of heading.swift between two places.
// loop <pid> <log> <seconds>: drags the heading site above app and back, again and again, each in a process of its own, and
// says what happened when upaa does not say within 1.5 seconds that a row settled.
import ApplicationServices
import Foundation

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: CFTypeRef?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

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

func run(_ path: String, _ arguments: [String]) -> String {
    let process = Process(), pipe = Pipe()
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = pipe
    process.standardError = pipe
    try! process.run()
    let out = pipe.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return String(decoding: out, as: UTF8.self)
}

setbuf(stdout, nil)
let arguments = CommandLine.arguments
if arguments[1] == "post" {
    let x = Double(arguments[2])!, from = Double(arguments[3])!, to = Double(arguments[4])!
    post(.mouseMoved, at: CGPoint(x: x, y: from))
    post(.leftMouseDown, at: CGPoint(x: x, y: from))
    for step in 1...20 { post(.leftMouseDragged, at: CGPoint(x: x, y: from + (to - from) * Double(step) / 20)) }
    post(.leftMouseUp, at: CGPoint(x: x, y: to))
    exit(0)
}

let app = AXUIElementCreateApplication(pid_t(arguments[2])!)
let log = FileHandle(forReadingAtPath: arguments[3])!
let end = Date().addingTimeInterval(Double(arguments[4])!)
func place(_ name: String) -> CGPoint { triangle(name, in: app)! }
/// What upaa has said since the last call, once it says that a row settled, or after so many seconds.
func said(within seconds: Double) -> String {
    let end = Date().addingTimeInterval(seconds)
    var all = ""
    repeat {
        all += String(decoding: log.readDataToEndOfFile(), as: UTF8.self)
        if all.contains("#717 settled") { break }
        usleep(10_000)
    } while Date() < end
    return all
}
func drag(_ from: CGPoint, _ to: CGPoint) {
    let out = run(arguments[0], ["post", "\(from.x + 20)", "\(from.y)", "\(to.y)"])
    if !out.isEmpty { print(out) }
}
let up = (from: place("site"), to: place("app"))
_ = said(within: 0)
drag(up.from, up.to)
_ = said(within: 2)
let down = (from: place("site"), to: place("Other"))
print("up", up, "down", down)
var above = true, count = 0, lost = 0, back = 0
while Date() < end {
    let way = above ? down : up
    drag(way.from, way.to)
    count += 1
    var words = said(within: 1.5)
    let settled = words.contains("#717 settled")
    if settled, !words.contains("#717 settled by 0") { above.toggle(); continue }
    if settled { back += 1 } else { lost += 1 }
    let pressed = CGEventSource.buttonState(.combinedSessionState, button: .left)
    print("---- drag \(count), \(above ? "down" : "up"), \(settled ? "went back" : "did not settle"); the Mac has the button \(pressed ? "down" : "up"), the pointer at \(CGEvent(source: nil)?.location ?? .zero), wanted \(way.to)")
    print(words)
    if !settled {
        let sample = run("/usr/bin/sudo", ["sample", arguments[2], "1"])
        print(sample.components(separatedBy: "\n").drop { !$0.contains("Main") && !$0.contains("main-thread") }.prefix(70).joined(separator: "\n"))
        words = said(within: 3)
        print("---- 3 seconds later:\n\(words)")
        drag(way.from, way.to)
        print("---- after another:\n\(said(within: 2))")
    }
    above = place("site").y < place("app").y
}
print("== \(count) drags, \(lost) did not settle, \(back) went back")
