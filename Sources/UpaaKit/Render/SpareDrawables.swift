import MetalKit

/// The drawables a pane's layer keeps beside the one it shows (#371). Each is a picture of the pane at four bytes a
/// pixel, 46 MiB for a pane that fills a 5K screen, and the layer keeps up to three for as long as the pane is open. A
/// pane that rests without the keyboard gives up the ones it does not show. Making one again takes a frame some 20 ms
/// longer, so the pane that is typed into keeps its own, and a pane that gets the keyboard makes them before its first
/// key.
final class SpareDrawables {
    /// How long after its last frame a pane rests. Longer than between the mascot's pictures.
    static let restDelay: TimeInterval = 5
    /// The smallest drawable there is. A layer lets go of drawables of another size than its own.
    static let restSize = CGSize(width: 1, height: 1)

    private unowned let view: MTKView
    /// The pane has the keyboard.
    var typing = false
    private var lastFrame: DispatchTime = .now()
    private var waiting = false
    /// Given up, and not made again since for the keyboard.
    private var missing = false
    private var layer: CAMetalLayer? { view.layer as? CAMetalLayer }

    init(of view: MTKView) {
        self.view = view
    }

    /// The view drew a frame. The one wait under way covers every frame that comes while it runs.
    func drew() {
        lastFrame = .now()
        if typing, missing {
            missing = false
            // A second frame while the first is on its way to the screen, so that the layer makes another drawable.
            DispatchQueue.main.async { [weak view] in view?.draw() }
        }
        guard !waiting else { return }
        waiting = true
        wait()
    }

    private func wait() {
        DispatchQueue.main.asyncAfter(deadline: lastFrame + Self.restDelay) { [weak self] in
            guard let self else { return }
            guard .now() >= self.lastFrame + Self.restDelay else { return self.wait() }
            self.waiting = false
            if !self.typing { self.giveUp() }
        }
    }

    /// Lets go of the drawables that are not on screen. The one that is stays until the next frame.
    /// The view's own drawableSize, which the grid is fitted to, stays as it was (MTKView does not document that); where
    /// it followed the layer's instead, the layer takes its size back at once.
    func giveUp() {
        missing = true
        let size = view.drawableSize
        layer?.drawableSize = Self.restSize
        if view.drawableSize != size { layer?.drawableSize = size }
    }

    /// Gives the layer its size back, before a frame asks it for a drawable.
    func takeBack() {
        guard let layer, layer.drawableSize == Self.restSize else { return }
        layer.drawableSize = view.drawableSize
    }
}
