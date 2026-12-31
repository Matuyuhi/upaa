// A window whose MTKViews come and go, with nothing of upaa's: does macOS keep a picture of each?
import AppKit
import MetalKit
final class Draws: NSObject, MTKViewDelegate {
    let queue: MTLCommandQueue
    init(_ queue: MTLCommandQueue) { self.queue = queue }
    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}
    func draw(in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable, let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        encoder.endEncoding(); buffer.present(drawable); buffer.commit()
    }
}
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 657, height: 478), styleMask: [.titled], backing: .buffered, defer: false)
window.makeKeyAndOrderFront(nil)
let device = MTLCreateSystemDefaultDevice()!, draws = Draws(device.makeCommandQueue()!)
let opaque = CommandLine.arguments[1] == "opaque"
var count = 0
Timer.scheduledTimer(withTimeInterval: 0.4, repeats: true) { timer in
    window.contentView!.subviews.forEach { $0.removeFromSuperview() }
    count += 1
    guard count <= 16 else { timer.invalidate(); return }
    let view = MTKView(frame: window.contentView!.bounds, device: device)
    view.isPaused = true; view.enableSetNeedsDisplay = false; view.delegate = draws
    view.layer?.isOpaque = opaque
    window.contentView!.addSubview(view)
    DispatchQueue.main.async { view.draw() }
}
app.activate(ignoringOtherApps: true)
app.run()
