"""Throwaway (#371): times frames, and with "trial" adds switches (UPAA_X) for hidden tabs and the restore picture."""
import sys

path = "Sources/UpaaKit/Terminal/TerminalView.swift"
text = open(path).read()


def sub(old, new):
    global text
    assert text.count(old) == 1, old
    text = text.replace(old, new)


sub("    let session: TerminalSession\n", '''    let session: TerminalSession
    static let x = ProcessInfo.processInfo.environment["UPAA_X"] ?? ""
    private var cameBack: UInt64?
    private var lastProbe: UInt64 = 0
    private var justFocused = false
    private var focusedAt: UInt64?
    static func note(_ text: String) { FileHandle.standardError.write(Data((text + "\\n").utf8)) }
''')
sub("        super.viewDidMoveToWindow()\n", '''        super.viewDidMoveToWindow()
        if window != nil { cameBack = DispatchTime.now().uptimeNanoseconds }
''')
sub("            renderer.focused = focused\n", '''            renderer.focused = focused
            justFocused = focused
''')
sub("        // Register to receive the next change notification before drawing.\n", '''        let began = DispatchTime.now().uptimeNanoseconds
        let kind = cameBack != nil ? "back" : justFocused ? "focus" : focusedAt.map({ began - $0 > 150_000_000 }) == true ? "firstkey" : focusedAt != nil ? "afterfocus" : began - lastProbe > 5_500_000_000 ? "rest" : "busy"
        let from = cameBack ?? began
        cameBack = nil
        if justFocused { focusedAt = began } else if kind == "firstkey" { focusedAt = nil }
        justFocused = false
        lastProbe = began
        // Register to receive the next change notification before drawing.
''')
sub("              let commandBuffer = commandQueue.makeCommandBuffer()\n        else { return }\n", '''              let commandBuffer = commandQueue.makeCommandBuffer()
        else { return }
        commandBuffer.addCompletedHandler { _ in
            Self.note("DONE \\(kind) \\(Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6)")
        }
        drawable.addPresentedHandler { shown in
            guard shown.presentedTime > 0 else { return }
            Self.note("SHOWN \\(kind) \\(shown.presentedTime * 1000 - Double(from) / 1e6)")
        }
''')
open(path, "w").write(text)
