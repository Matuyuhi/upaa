// read.swift <pid>            what the element with the keyboard gives, and what is around it
// read.swift time <pid> <n>   how long n reads of its text take
import ApplicationServices
import Foundation
func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func ask(_ e: AXUIElement, _ n: String, _ p: AnyObject) -> AnyObject? { var v: CFTypeRef?; let r = AXUIElementCopyParameterizedAttributeValue(e, n as CFString, p, &v); return r == .success ? v : "error \(r.rawValue)" as NSString }
func range(_ l: Int, _ n: Int) -> AnyObject { var r = CFRange(location: l, length: n); return AXValueCreate(.cfRange, &r)! }
func short(_ v: AnyObject?) -> String {
    guard let v else { return "nil" }
    if CFGetTypeID(v) == AXValueGetTypeID() {
        let a = v as! AXValue; var r = CFRange(), c = CGRect.zero
        if AXValueGetValue(a, .cfRange, &r) { return "range \(r.location),\(r.length)" }
        if AXValueGetValue(a, .cgRect, &c) { return "rect \(Int(c.minX)),\(Int(c.minY)) \(Int(c.width))x\(Int(c.height))" }
    }
    let s = "\(v)".replacingOccurrences(of: "\n", with: "⏎"); return s.count > 160 ? "\(s.prefix(90)) ... \(s.suffix(50)) (\(s.count))" : s
}
func role(_ e: AXUIElement) -> String { "\(short(attr(e, "AXRole")))/\(short(attr(e, "AXSubrole")))" }
let args = CommandLine.arguments
let timing = args[1] == "time"
let app = AXUIElementCreateApplication(pid_t(args[timing ? 2 : 1])!)
AXUIElementSetMessagingTimeout(app, 5)
guard let f = attr(app, "AXFocusedUIElement") else { print("no focused element; trusted \(AXIsProcessTrusted())"); exit(0) }
let e = f as! AXUIElement
if timing {
    let n = Int(args[3])!
    for name in ["AXRole", "AXValue", "AXSelectedTextRange"] {
        var ms: [Double] = []
        for _ in 0..<n { let t = DispatchTime.now().uptimeNanoseconds; _ = attr(e, name); ms.append(Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6) }
        ms.sort(); print(String(format: "%@: median %.2f ms, 90%% %.2f ms, longest %.2f ms", name, ms[n / 2], ms[n * 9 / 10], ms[n - 1]))
    }
    print("characters: \(short(attr(e, "AXNumberOfCharacters")))"); exit(0)
}
var names: CFArray?; AXUIElementCopyAttributeNames(e, &names)
for n in names as? [String] ?? [] where !["AXTopLevelUIElement", "AXWindow"].contains(n) {
    var s: DarwinBoolean = false; AXUIElementIsAttributeSettable(e, n as CFString, &s)
    print("  \(n)\(s.boolValue ? " (settable)" : "") = \(n == "AXChildren" || n == "AXParent" ? "" : short(attr(e, n)))")
}
AXUIElementCopyParameterizedAttributeNames(e, &names); print("  asks: \((names as? [String] ?? []).joined(separator: " "))")
for (n, p) in [("AXLineForIndex", 0 as NSNumber as AnyObject), ("AXRangeForLine", 1 as NSNumber), ("AXStringForRange", range(0, 20)), ("AXBoundsForRange", range(0, 5)), ("AXAttributedStringForRange", range(0, 5))] { print("  \(n) = \(short(ask(e, n, p)))") }
print("  children: \((attr(e, "AXChildren") as? [AXUIElement] ?? []).map(role))")
var up = e; for _ in 0..<4 { guard let p = attr(up, "AXParent") else { break }; up = p as! AXUIElement; print("  in \(role(up)) with \((attr(up, "AXChildren") as? [AXUIElement] ?? []).map(role))") }
if let box = ask(e, "AXBoundsForRange", range(0, 1)), CFGetTypeID(box) == AXValueGetTypeID() {
    var c = CGRect.zero; AXValueGetValue(box as! AXValue, .cgRect, &c)
    var hit: AXUIElement?; AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(c.midX), Float(c.midY), &hit); print("  at its first character: \(hit.map(role) ?? "nothing")")
}
