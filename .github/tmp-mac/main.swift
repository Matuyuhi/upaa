// A stand-in app that shows upaa's own ListSheet and prints what it does. main <none|shared|announce|table>
import AppKit
setvbuf(stdout, nil, _IOLBF, 0)
enum Chrome {
    static let smallText: CGFloat = 11, text: CGFloat = 12
    static func label(_ t: String, size: CGFloat, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: size); l.textColor = color; return l
    }
    static func spacer() -> NSView { let v = NSView(); v.setContentHuggingPriority(.init(1), for: .horizontal); return v }
}
let names = [("差分の表示を直す", "~/upaa"), ("テストを足す", "~/upaa"), ("zsh", "~/upaa/core"), ("npm run dev", "~/web"),
             ("かな", "~/web"), ("仮名", "~/web"), ("カナ", "~/web"), ("vim README.md", "~/upaa")]
let variant = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "none"
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 100, y: 300, width: 900, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    var list: ListSheet?
    var last = ""
    func applicationDidFinishLaunching(_: Notification) {
        window.title = "stand-in"; window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        print("responds to moveDownAndModifySelection:", NSTableView.instancesRespond(to: #selector(NSResponder.moveDownAndModifySelection(_:))))
        Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { _ in MainActor.assumeIsolated { self.state() } }
        show()
    }
    func show() {
        let made = ListSheet(on: window, columns: ["名前", "フォルダー", "閉じた時刻"], placeholder: "名前とフォルダーを検索", openTitle: { "\($0) 個のタブを開く" }) {
            print("   closed"); self.list = nil
        }
        made.fill(names.map { n in ListSheet.Row(text: n.0 + " " + n.1) { c in
            c == 0 ? Chrome.label(n.0, size: 12) : Chrome.label(c == 1 ? n.1 : "2 分前", size: 12, color: .secondaryLabelColor) } }) { print("   opened", $0) }
        list = made
        if variant == "shared" { made.search.setAccessibilitySharedFocusElements([made.table]); made.search.cell?.setAccessibilitySharedFocusElements([made.table]) }
        if variant == "table" { made.table.refusesFirstResponder = false; made.table.window?.makeFirstResponder(made.table) }
        if variant == "announce" {
            NotificationCenter.default.addObserver(forName: NSTableView.selectionDidChangeNotification, object: made.table, queue: nil) { _ in MainActor.assumeIsolated {
                let row = made.table.selectedRow; guard row >= 0 else { return }
                let words = (0..<3).compactMap { (made.table.view(atColumn: $0, row: row, makeIfNecessary: true) as? NSTableCellView)?.subviews.first as? NSTextField }.map(\.stringValue).joined(separator: ", ")
                NSAccessibility.post(element: made.table.window!, notification: .announcementRequested, userInfo: [.announcement: words, .priority: NSAccessibilityPriorityLevel.high.rawValue])
            } }
        }
    }
    func state() {
        var now = "no sheet"
        if let list {
            let editor = list.search.currentEditor() as? NSTextView
            let r = list.table.window?.firstResponder
            now = "text '\(editor?.string ?? list.search.stringValue)' marked \(editor?.hasMarkedText() ?? false) keyboard \(editor != nil && r === editor ? "field" : r.map { String(describing: type(of: $0)) } ?? "-") rows \(list.table.numberOfRows) chosen \(Array(list.table.selectedRowIndexes)) '\(list.openButton.title)'"
        }
        if now != last { print(String(format: "%.2f   ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000)) + now); last = now }
    }
    @objc func again(_: Any?) { if list == nil { show() } }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let bar = NSMenu()
for (title, items) in [("App", [("Quit", #selector(NSApplication.terminate(_:)), "q")]), ("Edit", [("Select All", #selector(NSResponder.selectAll(_:)), "a"), ("Show", #selector(Delegate.again(_:)), "t")])] {
    let item = NSMenuItem(title: title, action: nil, keyEquivalent: ""), menu = NSMenu(title: title)
    for (t, a, k) in items { menu.addItem(withTitle: t, action: a, keyEquivalent: k) }
    item.submenu = menu; bar.addItem(item)
}
app.mainMenu = bar
let delegate = MainActor.assumeIsolated { Delegate() }
app.delegate = delegate
app.run()
