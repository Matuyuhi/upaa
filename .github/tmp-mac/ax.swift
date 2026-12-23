// ax dump <pid>            every element of the app's windows, one per line
// ax texts <pid> <seconds> the texts, each time they change, with the time
import ApplicationServices
import Foundation
setvbuf(stdout, nil, _IOLBF, 0)
func attr(_ e: AXUIElement, _ n: String) -> AnyObject? {
    var v: CFTypeRef?
    return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil
}
func rect(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = attr(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = attr(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
func one(_ v: AnyObject?) -> String { v.map { "\($0)".replacingOccurrences(of: "\n", with: "⏎").prefix(300).description } ?? "" }
var count = 0
/// Leaves out what is right of AXMAXX or left of AXMINX with all in it, to see the shortcut without the list of actions.
let maxX = Double(ProcessInfo.processInfo.environment["AXMAXX"] ?? "") ?? 1e9
let minX = Double(ProcessInfo.processInfo.environment["AXMINX"] ?? "") ?? -1e9
func walk(_ e: AXUIElement, _ depth: Int, _ visit: (AXUIElement, Int) -> Void) {
    count += 1
    if depth > 40 || count > 6000 || one(attr(e, "AXRole")) == "AXMenuBar" { return }
    if maxX < 1e9 || minX > -1e9, depth > 1 {
        let r = rect(e)
        if r.width > 0, r.minX > maxX || r.maxX < minX { return }
    }
    visit(e, depth)
    for c in attr(e, "AXChildren") as? [AXUIElement] ?? [] { walk(c, depth + 1, visit) }
}
let args = CommandLine.arguments
let app = AXUIElementCreateApplication(pid_t(args[2])!)
AXUIElementSetMessagingTimeout(app, 5)
if args[1] == "trusted" { print("AX trusted:", AXIsProcessTrusted()); exit(0) }
if args[1] == "dump" {
    let roots = args.count > 3 && args[3] == "all" ? [app] : (attr(app, "AXWindows") as? [AXUIElement] ?? [])
    print("windows:", roots.count, "trusted:", AXIsProcessTrusted())
    for w in roots {
        walk(w, 0) { e, d in
            let r = rect(e)
            if r.minX > maxX || r.minY > 1000 { return }
            let words = ["AXTitle", "AXDescription", "AXValue", "AXHelp", "AXIdentifier"].compactMap { n -> String? in
                let s = one(attr(e, n)); return s.isEmpty ? nil : "\(n.dropFirst(2))=\(s)"
            }.joined(separator: " | ")
            print("\(d) \(one(attr(e, "AXRole")))/\(one(attr(e, "AXSubrole"))) [\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height))] \(words)")
        }
    }
    exit(0)
}
// ax click <pid> <text> [times] [role] [which]: clicks the middle of the element that has the text, as a person does
if args[1] == "click" {
    let text = args[3], times = args.count > 4 ? Int(args[4])! : 1, role = args.count > 5 ? args[5] : "", which = args.count > 6 ? Int(args[6])! : 0
    var found: [CGRect] = []
    walk(app, 0) { e, _ in
        guard role.isEmpty || one(attr(e, "AXRole")) == role else { return }
        guard text == "*" || ["AXTitle", "AXDescription", "AXValue", "AXIdentifier"].contains(where: { one(attr(e, $0)).contains(text) }) else { return }
        let r = rect(e); if r.minX <= maxX, r.minX >= minX, r.width > 1, r.height > 1, !found.contains(r) { found.append(r) }
    }
    guard found.count > which else { print("NOT FOUND: \(text)"); exit(1) }
    let r = found[which], p = CGPoint(x: r.midX, y: r.midY)
    print("click \(text) x\(times) at \(Int(p.x)),\(Int(p.y)) (\(found.count) found)")
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap); usleep(200_000)
    for n in 1...times {
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
            e?.setIntegerValueField(.mouseEventClickState, value: Int64(n)); e?.post(tap: .cghidEventTap); usleep(40_000)
        }
    }
    exit(0)
}
let end = Date().addingTimeInterval(Double(args[3])!)
var last: [String] = []
while Date() < end, kill(pid_t(args[2])!, 0) == 0 {
    var now: [String] = []
    count = 0
    for w in attr(app, "AXWindows") as? [AXUIElement] ?? [] {
        walk(w, 0) { e, _ in
            let role = one(attr(e, "AXRole"))
            guard ["AXStaticText", "AXImage", "AXRadioButton"].contains(role) else { return }
            let text = role == "AXStaticText" ? one(attr(e, "AXValue")) : one(attr(e, "AXDescription"))
            if text.isEmpty { return }
            let r = rect(e)
            now.append("\(role.dropFirst(2)) \(text) (\(Int(r.minX))+\(Int(r.width)))")
        }
    }
    if now != last {
        let t = String(format: "%.2f", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000))
        print("\(t) - \(last.filter { !now.contains($0) })")
        print("\(t) + \(now.filter { !last.contains($0) })")
        last = now
    }
    usleep(100_000)
}
