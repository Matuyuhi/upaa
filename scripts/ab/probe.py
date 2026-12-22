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
    static func note(_ text: String) { FileHandle.standardError.write(Data((text + "\\n").utf8)) }
''')
sub("        super.viewDidMoveToWindow()\n", '''        super.viewDidMoveToWindow()
        if window != nil { cameBack = DispatchTime.now().uptimeNanoseconds }
''')
sub("        // Register to receive the next change notification before drawing.\n", '''        let began = DispatchTime.now().uptimeNanoseconds
        let kind = cameBack != nil ? "back" : began - lastProbe > 5_500_000_000 ? "rest" : "busy"
        let from = cameBack ?? began
        cameBack = nil
        lastProbe = began
        // Register to receive the next change notification before drawing.
''')
sub("        commandBuffer.present(drawable)\n", '''        commandBuffer.addCompletedHandler { _ in
            Self.note("DONE \\(kind) \\(Double(DispatchTime.now().uptimeNanoseconds - from) / 1e6)")
        }
        drawable.addPresentedHandler { shown in
            guard shown.presentedTime > 0 else { return }
            Self.note("SHOWN \\(kind) \\(shown.presentedTime * 1000 - Double(from) / 1e6)")
        }
        commandBuffer.present(drawable)
''')
if "trial" in sys.argv:
    sub("        if window == nil { spareDrawables.giveUp() }\n", '''        if window == nil { spareDrawables.giveUp() }
        if window == nil, let metal = layer as? CAMetalLayer {
            if Self.x.contains("relayer") {
                let new = CAMetalLayer()
                new.device = metal.device
                new.pixelFormat = metal.pixelFormat
                new.framebufferOnly = metal.framebufferOnly
                new.isOpaque = metal.isOpaque
                new.contentsScale = metal.contentsScale
                new.contentsGravity = metal.contentsGravity
                new.colorspace = metal.colorspace
                new.drawableSize = SpareDrawables.restSize
                layer = new
            }
            if Self.x.contains("rewants") {
                wantsLayer = false
                wantsLayer = true
                (layer as? CAMetalLayer)?.drawableSize = SpareDrawables.restSize
            }
            Self.note("HIDDEN view \\(drawableSize) layer \\((layer as? CAMetalLayer)?.drawableSize ?? .zero) \\(type(of: layer))")
        }
''')
    sub("    /// A tab that comes back into the window needs a frame, since", '''    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        guard Self.x.contains("flushwill"), new == nil, window != nil, let metal = layer as? CAMetalLayer else { return }
        metal.presentsWithTransaction = true
        metal.drawableSize = SpareDrawables.restSize
        if let drawable = metal.nextDrawable(), let buffer = commandQueue.makeCommandBuffer() {
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = drawable.texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].storeAction = .store
            buffer.makeRenderCommandEncoder(descriptor: pass)?.endEncoding()
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
        }
        CATransaction.flush()
        metal.presentsWithTransaction = false
    }

    /// A tab that comes back into the window needs a frame, since''')
    # The frame of a tab that comes back, drawn in the same transaction that puts the tab in the window.
    sub('''            return event
        }
        redraw()
    }

    override func viewDidChangeBackingProperties''', '''            return event
        }
        if Self.x.contains("sync"), let metal = layer as? CAMetalLayer, drawableSize.width > 0, gridSize != (0, 0) {
            metal.presentsWithTransaction = true
            draw()
            metal.presentsWithTransaction = false
        } else {
            redraw()
        }
    }

    override func viewDidChangeBackingProperties''')
    sub('''        commandBuffer.present(drawable)
        commandBuffer.commit()
''', '''        if (layer as? CAMetalLayer)?.presentsWithTransaction == true {
            commandBuffer.commit()
            commandBuffer.waitUntilScheduled()
            drawable.present()
        } else {
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
''')
open(path, "w").write(text)

if "trial" in sys.argv:
    path = "Sources/UpaaKit/App/AppDelegate.swift"
    text = open(path).read()
    sub("        window.restorationClass = Self.self\n", '''        window.restorationClass = Self.self
        if TerminalView.x.contains("nosnap") { window.disableSnapshotRestoration() }
''')
    open(path, "w").write(text)
