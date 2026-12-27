// A stand-in app with upaa's own ListSheet. main pictures <folder for the pictures> | main measure <folder with transcripts> <count>
import AppKit
import os
setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
func footprint() -> Double {
    var info = task_vm_info_data_t(), count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
    return Double(info.phys_footprint) / 1048576
}
func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
struct Session { let title, folder, used: String; let said: [String] }
@MainActor final class Delegate: NSObject, NSApplicationDelegate {
    let window = NSWindow(contentRect: NSRect(x: 60, y: 200, width: 900, height: 560), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    var list: ListSheet?
    func applicationDidFinishLaunching(_: Notification) {
        window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if args[1] == "pictures" { await pictures() } else { await measure() }
            exit(0)
        }
    }
    func show(_ rows: [Session], _ urls: [URL]) -> ListSheet {
        let made = ListSheet(on: window, columns: [String(localized: "Title"), String(localized: "Folder"), String(localized: "Last Used")], placeholder: String(localized: "Search Titles, Folders and Conversations"), onClose: {})
        made.fill(rows.map { r in ListSheet.Row(text: r.title + " " + r.folder) { c in c == 0 ? Chrome.label(r.title, size: 12) : Chrome.label(c == 1 ? r.folder : r.used, size: 12, color: .secondaryLabelColor) } }, conversations: ConversationSearch(urls)) { print("opened", $0) }
        list = made; return made
    }
    func type(_ s: String, _ l: ListSheet) { l.search.stringValue = s; l.search.currentEditor()?.selectedRange = NSRange(location: (s as NSString).length, length: 0); l.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification)) }
    func shoot(_ name: String) async {
        try? await Task.sleep(for: .seconds(1.2))
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); p.arguments = ["-x", "-o", "-l", String(window.attachedSheet!.windowNumber), args[2] + "/" + name + ".png"]
        try? p.run(); while p.isRunning { try? await Task.sleep(for: .milliseconds(50)) }
    }
    func pictures() async {
        let work = args[2] + "/t"; try? FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
        func user(_ s: String) -> String { #"{"type":"user","message":{"role":"user","content":"\#(s)"}}"# + "\n" }
        var rows = [
            Session(title: "カーソルの形を設定に足す", folder: "~/upaa", used: "昨日", said: ["カーソル"]),
            Session(title: "設定画面を直す", folder: "~/upaa", used: "3 時間前", said: ["入力を待つあいだ、カーソルの点滅が止まらないので直して", "カーソル", "カーソル"]),
            Session(title: "日本語の変換", folder: "~/upaa", used: "2 日前", said: ["変換中はカーソルを下線の終わりに置くようにしました。"] + [String](repeating: "カーソル", count: 6)),
            Session(title: "入力欄の見た目", folder: "~/web", used: "5 日前", said: ["フォーカスしたときのカーソルの色をそろえて、文字の濃さは今のままで、ほかの欄の見た目とも合わせてから、もう一度見せてください。長い文はここで切れます。"]),
            Session(title: "環境変数を足す", folder: "~/web", used: "6 日前", said: ["API_KEY=sk-ant-api03-Ab3dEf6hIj9kLm2nOp5qRs8tUv1wXy4z を .env に書いて"]),
        ]
        for i in 0 ..< 30 { rows.append(Session(title: "リリースの準備 \(i)", folder: "~/upaa", used: "\(i + 7) 日前", said: ["テストが全部通ってから公開してください"] + [String](repeating: "テスト", count: i))) }
        for t in ["テストを足す", "遅いテストを調べる", "API のテスト"] { rows.append(Session(title: t, folder: "~/upaa", used: "昨日", said: [])) }
        var urls: [URL] = []
        for (i, r) in rows.enumerated() { let u = URL(fileURLWithPath: work + "/\(i)"); try? r.said.map(user).joined().write(to: u, atomically: true, encoding: .utf8); urls.append(u) }
        let l = show(rows, urls)
        await shoot("0-empty"); type("カーソル", l); await shoot("1-found")
        NSApp.appearance = NSAppearance(named: .darkAqua); type("テスト", l); await shoot("2-many")
        if let first = (0 ..< l.table.numberOfRows).first(where: { l.table.rowView(atRow: $0, makeIfNecessary: true) is FoundRow }) { l.table.selectRowIndexes([first], byExtendingSelection: false); l.table.scrollRowToVisible(first + 3) }
        await shoot("3-many-chosen")
        type("カーソりゅ", l); await shoot("4-none")
        NSApp.appearance = NSAppearance(named: .aqua); type("API_KEY", l); await shoot("5-key")
        // One that is still at it: the last transcript is a pipe that nobody writes to.
        var slow = urls; mkfifo(work + "/pipe", 0o600); slow[4] = URL(fileURLWithPath: work + "/pipe")
        window.endSheet(window.attachedSheet!); try? await Task.sleep(for: .seconds(1))
        let s = show(rows, slow); type("カーソル", s); await shoot("6-searching")
        for r in 0 ..< s.table.numberOfRows { print("row", r, "cell 0 at", s.table.frameOfCell(atColumn: 0, row: r), "views", s.table.rowView(atRow: r, makeIfNecessary: false)?.subviews.map { "\(Swift.type(of: $0)) \($0.frame)" } ?? []) }
    }
    var worst = 0.0, last = 0.0
    func startTimer() {
        Timer.scheduledTimer(withTimeInterval: 0.001, repeats: true) { _ in MainActor.assumeIsolated { let now = CACurrentMediaTime(); if self.last > 0 { self.worst = max(self.worst, now - self.last) }; self.last = now } }
    }
    func measure() async {
        let count = Int(args[3])!, urls = (0 ... count).map { URL(fileURLWithPath: args[2] + "/\($0).jsonl") }
        let bytes = urls.map { (try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int) ?? 0 }.reduce(0, +)
        startTimer()
        do {
            let plain = ListSheet(on: window, columns: ["a", "b", "c"], placeholder: "", onClose: {})
            plain.fill((0 ... count).map { n in ListSheet.Row(text: "セッション \(n)") { _ in Chrome.label("セッション \(n)", size: 12) } }) { _ in }
            for words in ["セ", "セッ", "1", "12"] { worst = 0; type(words, plain); try? await Task.sleep(for: .milliseconds(400)); print(String(format: "without conversations, '%@': the main thread's longest wait %.1f ms", words, worst * 1000)) }
            window.endSheet(window.attachedSheet!); try? await Task.sleep(for: .seconds(1))
        }
        let l = show((0 ... count).map { Session(title: "セッション \($0)", folder: "~/upaa", used: "昨日", said: []) }, urls)
        print(String(format: "%d transcripts, %.0f MB, footprint %.1f MB", urls.count, Double(bytes) / 1e6, footprint()))
        try? await Task.sleep(for: .seconds(1))
        for words in ["カーソル", "カーソル", "range resized", "設定", "e", "見つからない言葉"] {
            let before = footprint(), c = cpu(), start = CACurrentMediaTime(); var most = before; worst = 0
            type(words, l); let key = CACurrentMediaTime() - start
            while l.searching { most = max(most, footprint()); try? await Task.sleep(for: .milliseconds(5)) }
            print(String(format: "'%@': %.2f s with the pause, cpu %.2f s, %d lines, footprint %.1f → at most %.1f MB, typing took %.1f ms, the main thread's longest wait %.1f ms", words, CACurrentMediaTime() - start, cpu() - c, l.table.numberOfRows, before, most, key * 1000, worst * 1000))
        }
        worst = 0; var keys = 0.0
        for n in 1 ... 40 { let t = CACurrentMediaTime(); type(String("the panel keeps its width while the window is".prefix(n)), l); keys = max(keys, CACurrentMediaTime() - t); try? await Task.sleep(for: .milliseconds(n % 8 == 0 ? 400 : 60)) }
        print(String(format: "40 letters typed during searches: longest %.1f ms, the main thread's longest wait %.1f ms, footprint %.1f MB", keys * 1000, worst * 1000, footprint()))
    }
}
if args[1] == "bench" {
    let urls = (0 ... Int(args[3])!).map { URL(fileURLWithPath: args[2] + "/\($0).jsonl") }
    func time(_ name: String, _ work: () -> Int) { for _ in 0 ..< 2 { let s = CACurrentMediaTime(), n = work(); print(String(format: "bench %@: %.3f s, %d", name, CACurrentMediaTime() - s, n)) } }
    func b(_ s: String) -> [UInt8] { Array(s.utf8) }
    let user = b(#""type":"user""#), claude = b(#""type":"assistant""#), queued = b(#""type":"queued_command""#), tool = b(#""type":"tool_result""#), text = b(#""type":"text""#)
    func each(_ f: (UnsafeRawBufferPointer) -> Int) -> Int { var n = 0; for u in urls { FileLines.read(u, while: { true }) { l in autoreleasepool { n += f(l) } } }; return n }
    time("lines") { each { _ in 1 } }
    time("one memmem all through") { each { $0.has(queued) ? 1 : 0 } }
    time("wanted, not a tool's") { each { l in (l.has(user) || l.has(claude) || l.has(queued)) && !l.has(tool) ? 1 : 0 } }
    time("to decode") { each { l in (l.has(user) || l.has(claude) || l.has(queued)) && !l.has(tool) && (l.has(text) || !l.has(claude)) ? 1 : 0 } }
    time("decoded") { each { ConversationLine.texts(in: $0).count } }
    let words = SearchWords("カーソル")
    time("with the words") { each { ConversationLine.texts(in: $0).filter(words.all).count } }
    time("with range of") { each { ConversationLine.texts(in: $0).filter { $0.range(of: "カーソル", options: .caseInsensitive) != nil }.count } }
    time("4 at a time") { let n = OSAllocatedUnfairLock(initialState: 0); DispatchQueue.concurrentPerform(iterations: 4) { k in var i = k, m = 0; while i < urls.count { FileLines.read(urls[i], while: { true }) { l in autoreleasepool { m += ConversationLine.texts(in: l).filter(words.all).count } }; i += 4 }; n.withLock { [m] in $0 += m } }; return n.withLock { $0 } }
    print("cores", ProcessInfo.processInfo.activeProcessorCount); exit(0)
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = MainActor.assumeIsolated { Delegate() }
app.delegate = delegate
app.run()
