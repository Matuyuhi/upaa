import sys
path = sys.argv[1] + "/Sources/UpaaKit/Terminal/TerminalView.swift"
text = open(path).read()
def sub(old, new):
    global text
    assert text.count(old) == 1, old
    text = text.replace(old, new)
sub("    let session: TerminalSession\n", '''    let session: TerminalSession
    private var cameBack: UInt64?, keyAt: UInt64?
    static func note(_ text: String) { FileHandle.standardError.write(Data((text + "\\n").utf8)) }
''')
sub("        super.viewDidMoveToWindow()\n", '''        super.viewDidMoveToWindow()
        if window != nil { cameBack = DispatchTime.now().uptimeNanoseconds }
''')
sub("    override func keyDown(with event: NSEvent) {\n", '''    override func keyDown(with event: NSEvent) {
        let now = DispatchTime.now().uptimeNanoseconds
        Self.note("LATE key \\((ProcessInfo.processInfo.systemUptime - event.timestamp) * 1000)")
        keyAt = now
''')
sub("        // Register to receive the next change notification before drawing.\n", '''        let began = DispatchTime.now().uptimeNanoseconds
        let kind = cameBack != nil ? "tab" : keyAt != nil ? "key" : "other"
        let from = cameBack ?? keyAt ?? began
        cameBack = nil
        keyAt = nil
        // Register to receive the next change notification before drawing.
''')
sub("              let commandBuffer = commandQueue.makeCommandBuffer()\n        else { return }\n", '''              let commandBuffer = commandQueue.makeCommandBuffer()
        else { return }
        Self.note("WAIT \\(kind) \\(Double(DispatchTime.now().uptimeNanoseconds - began) / 1e6)")
        commandBuffer.addCompletedHandler { _ in
            Self.note("DONE \\(kind) \\(Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6)")
        }
        drawable.addPresentedHandler { shown in
            guard shown.presentedTime > 0 else { return }
            Self.note("SHOWN \\(kind) \\(shown.presentedTime * 1000 - Double(from) / 1e6)")
        }
''')
open(path, "w").write(text)
