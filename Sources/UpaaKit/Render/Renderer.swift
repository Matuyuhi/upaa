import CUpaaCore
import Metal

/// Draws one terminal frame with Metal. Zig writes the cell data directly into the Metal buffer.
final class Renderer {
    static let pixelFormat = MTLPixelFormat.bgra8Unorm

    /// The font, atlas and pipelines this pane shares with the others, at the scale of the screen it is on (use).
    private(set) var cache: RenderCache
    var device: MTLDevice { cache.device }
    /// Size of one cell (pixels).
    var cellSize: (width: Int, height: Int) { cache.cellSize }
    /// Margin around the grid (pixels). x is left and right, y is top and bottom.
    var padding: (top: Int, bottom: Int, horizontal: Int) {
        let points = Renderer.paddingPoints
        return (pixels(points.top + extraTop), pixels(points.bottom), pixels(points.horizontal))
    }
    /// Points kept free above the text on top of the margin, for chrome that floats over the terminal.
    /// The background still fills them.
    var extraTop: Double = 0

    /// Margin around the grid (points). The left, right, and bottom margins keep the text from being clipped by the window's rounded corners.
    /// The top margin is smaller because the title bar keeps the text away from the rounded corners.
    static let paddingPoints = (top: 2.0, bottom: 16.0, horizontal: 8.0)
    /// The room screenText has for each cell, in UTF-16. A character with many parts, such as an emoji of a family, takes more,
    /// but the cells around it leave theirs.
    private static let unitsPerCell = 4
    /// Each cell is drawn as one rectangle: a triangle strip of its four corners.
    private static let cellCorners = 4

    private let handle: OpaquePointer
    /// The last frames, each with the buffer its cells were written to. Those the GPU has finished go when the next one is
    /// drawn, so there is one, or two or three while frames come faster than the GPU draws them.
    private var frames: [(cells: MTLBuffer, commandBuffer: MTLCommandBuffer)] = []
    /// Seconds after the last draw until it should be drawn again (the mascot changes, or the find bar's search has
    /// more of the scrollback to go through), or nil if nothing waits on it.
    private(set) var redrawDelay: TimeInterval?

    /// The last frame's place in the scrollback, in rows: how many there are (the scrollback and the screen), the one
    /// at the top of the view, and how many are in view.
    private(set) var scroll = (total: 0, top: 0, visible: 0)
    /// The last frame's cell with the cursor, also while the program hides it. nil when it is not in view.
    private(set) var cursorCell: (col: Int, row: Int)?

    /// How much of the default background color covers what is behind the view (0 to 1).
    let backgroundOpacity: Double
    /// Whether the axolotl is drawn behind the text. Turning it on plays its greeting.
    var mascot = false {
        didSet { upaa_renderer_set_mascot(handle, mascot) }
    }

    /// Whether typing goes to this pane. Where it does not, the cursor is a hollow box (#313).
    var focused = true {
        didSet { upaa_renderer_set_focused(handle, focused) }
    }

    /// The axolotl says words in a bubble beside it for a while, if it is drawn here.
    func say(_ words: String) {
        words.withCString { upaa_renderer_say_mascot(handle, $0, words.utf8.count) }
    }

    /// nil if there is no memory for it.
    init?(cache: RenderCache, backgroundOpacity: Double = 1) {
        guard let handle = upaa_renderer_new(cache.handle) else { return nil }
        self.handle = handle
        self.cache = cache
        self.backgroundOpacity = backgroundOpacity
    }

    deinit {
        upaa_renderer_free(handle)
    }

    /// Draws with cache from the next frame on: the same font at another screen's scale.
    func use(_ cache: RenderCache) {
        upaa_renderer_set_font(handle, cache.handle)
        self.cache = cache
    }

    /// Pixels for points at the cache's scale.
    private func pixels(_ points: Double) -> Int { Int((points * cache.scale).rounded()) }

    /// Number of columns and rows that fit in a drawing target of size size (pixels).
    func gridSize(for size: (width: Int, height: Int)) -> (cols: Int, rows: Int) {
        (
            max(1, (size.width - 2 * padding.horizontal) / cellSize.width),
            max(1, (size.height - padding.top - padding.bottom) / cellSize.height)
        )
    }

    /// Size of the drawing target (pixels) that fits a cols x rows grid exactly.
    func pixelSize(cols: Int, rows: Int) -> (width: Int, height: Int) {
        (cols * cellSize.width + 2 * padding.horizontal, rows * cellSize.height + padding.top + padding.bottom)
    }

    /// Draws the session's current screen into the pass's drawing target. viewport is the size of the drawing target (pixels).
    /// preedit is the text being composed with IME.
    func draw(
        session: TerminalSession,
        preedit: MarkedText = MarkedText(),
        commandBuffer: MTLCommandBuffer,
        pass: MTLRenderPassDescriptor,
        viewport: (width: Int, height: Int)
    ) {
        // Allocate room for every cell that could fit in the drawing target, including cells that extend past the edges.
        let capacity = (viewport.width / cellSize.width + 1) * (viewport.height / cellSize.height + 1)
        let stride = MemoryLayout<UpaaCell>.stride
        guard let cellBuffer = cellBuffer(length: capacity * stride, for: commandBuffer) else { return }

        let cells = cellBuffer.contents().bindMemory(to: UpaaCell.self, capacity: capacity)
        let frame = preedit.withCore { upaa_renderer_frame(handle, session.handle, $0, cells, capacity) }
        cache.uploadAtlas(generation: frame.atlas_generation)
        scroll = (Int(clamping: frame.scroll_total), Int(clamping: frame.scroll_top), Int(clamping: frame.scroll_visible))
        // While the find bar's search goes through the scrollback, it goes on every frame.
        redrawDelay = frame.searching ? Chrome.frameInterval : frame.next_ms > 0 ? Double(frame.next_ms) / 1000 : nil

        // Colors are premultiplied by alpha, as Core Animation composites them.
        let bg = frame.background
        let alpha = backgroundOpacity
        pass.colorAttachments[0].clearColor = MTLClearColor(
            red: Double(bg.0) / 255 * alpha, green: Double(bg.1) / 255 * alpha, blue: Double(bg.2) / 255 * alpha, alpha: alpha)
        pass.colorAttachments[0].loadAction = .clear
        cursorCell = frame.cursor_in_view ? (col: Int(frame.cursor_col), row: Int(frame.cursor_row)) : nil
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        defer { encoder.endEncoding() }
        guard frame.cell_count > 0 else { return }

        let edge = frame.cursor_color
        var uniforms = Uniforms(
            viewport: SIMD2(Float(viewport.width), Float(viewport.height)),
            cell: SIMD2(Float(cellSize.width), Float(cellSize.height)),
            atlas: SIMD2(repeating: Float(cache.atlasTexture.width)),
            origin: SIMD2(Float(padding.horizontal), Float(padding.top)),
            lines: cache.lines,
            background: SIMD4(Float(bg.0) / 255, Float(bg.1) / 255, Float(bg.2) / 255, Float(alpha)),
            cursor: SIMD4(Float(edge.0) / 255, Float(edge.1) / 255, Float(edge.2) / 255, 1))
        encoder.setVertexBuffer(cellBuffer, offset: 0, index: 0)
        encoder.setVertexBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<Uniforms>.stride, index: 1)
        encoder.setFragmentTexture(cache.atlasTexture, index: 0)

        let count = Int(frame.cell_count)
        encoder.setRenderPipelineState(cache.backgroundPipeline)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.cellCorners, instanceCount: count)
        encoder.setRenderPipelineState(cache.glyphPipeline)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: Self.cellCorners, instanceCount: count)
    }

    /// Where the character at location, in UTF-16, of preedit is, composed over the last frame's screen. nil while the
    /// cursor is not in view.
    func cell(at location: Int, of preedit: MarkedText) -> (col: Int, row: Int)? {
        var col: UInt16 = 0, row: UInt16 = 0
        let byte = preedit.byte(at: location)
        guard preedit.withCore({ upaa_renderer_preedit_cell(handle, $0, byte, &col, &row) }) else { return nil }
        return (Int(col), Int(row))
    }

    /// What the session's screen of this many cells says now, whether or not it is drawn, for VoiceOver (#700). Made each
    /// time it is asked for.
    func screenText(of session: TerminalSession, cols: Int, rows: Int) -> ScreenText {
        let cells = cols * rows
        var starts = [UInt32](repeating: 0, count: cells), info = UpaaScreenText()
        let units = cells == 0 ? [] : [UInt16](unsafeUninitializedCapacity: cells * Self.unitsPerCell) { room, count in
            info = upaa_renderer_screen_text(handle, session.handle, room.baseAddress, room.count, &starts, cells)
            count = Int(info.len)
        }
        let selected = NSRange(Int(info.selected_start)..<Int(info.selected_end))
        return ScreenText(
            text: String(decoding: units, as: UTF16.self), starts: starts, cols: Int(info.cols), rows: Int(info.rows),
            selection: selected.length > 0 ? selected : NSRange(location: Int(info.has_cursor ? info.cursor : info.len), length: 0))
    }

    /// A buffer of at least length bytes for the frame that commandBuffer draws. The GPU has finished with it, since writing
    /// to one that it still reads would change the frame before (#620).
    private func cellBuffer(length: Int, for commandBuffer: MTLCommandBuffer) -> MTLBuffer? {
        func isFinished(_ commandBuffer: MTLCommandBuffer) -> Bool {
            commandBuffer.status.rawValue >= MTLCommandBufferStatus.completed.rawValue
        }
        let finished = frames.first { isFinished($0.commandBuffer) && $0.cells.length >= length }?.cells
        frames.removeAll { isFinished($0.commandBuffer) }
        guard let cells = finished ?? device.makeBuffer(length: length, options: .storageModeShared) else { return nil }
        frames.append((cells, commandBuffer))
        return cells
    }

    /// Something happened in the view, so the mascot's idle loop goes on for a while longer before it rests.
    func wakeMascot() {
        upaa_renderer_wake_mascot(handle)
    }

    /// The cell at a point (drawable pixels from the top-left), counted on past the grid's edges.
    func cell(x: Double, y: Double) -> (col: Int, row: Int) {
        (Int(((x - Double(padding.horizontal)) / Double(cellSize.width)).rounded(.down)),
         Int(((y - Double(padding.top)) / Double(cellSize.height)).rounded(.down)))
    }

    /// Plays the mascot's greeting again if the point (drawable pixels from the top-left) is on it. Returns whether it was.
    @discardableResult
    func pokeMascot(x: Double, y: Double) -> Bool {
        let place = cell(x: x, y: y)
        return upaa_renderer_poke_mascot(handle, Int32(place.col), Int32(place.row))
    }

    /// Same layout as Uniforms in Shaders/terminal.metal.
    private struct Uniforms {
        var viewport: SIMD2<Float>
        var cell: SIMD2<Float>
        var atlas: SIMD2<Float>
        var origin: SIMD2<Float>
        var lines: SIMD3<Float>
        var background: SIMD4<Float>
        var cursor: SIMD4<Float>
    }
}
