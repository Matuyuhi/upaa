import CUpaaCore
import Metal
import XCTest
@testable import UpaaKit

final class RendererTests: XCTestCase {
    /// An odd number of columns, so that the middle of a picture is the middle of a cell.
    private static let grid = (cols: 13, rows: 4)

    func testAFrameKeepsItsCellsWhileTheNextOneIsBuilt() throws { // #620
        let colors = ["255;0;0", "0;0;255"]
        // Each fills the screen with the color, and writes it at the top.
        let screens = colors.map { (text: "\u{1B}[48;2;\($0)m\u{1B}[2J\u{1B}[H\($0)", word: $0) }
        XCTAssertEqual(try middles(ofFramesOf: screens), colors)
    }

    func testAFrameKeepsItsGlyphsWhenTheAtlasStartsOverForTheNextOne() throws { // #622
        // Red blocks in every cell, then one dot, which leaves nothing where the block was in the atlas.
        let blocks = String(repeating: "█", count: Self.grid.cols * Self.grid.rows)
        let screens = [(text: "\u{1B}[H\u{1B}[38;2;255;0;0m\(blocks)\u{1B}[Hred", word: "red"), (text: "\u{1B}[2J\u{1B}[H.", word: ".")]
        let colors = try middles(ofFramesOf: screens) { cache, config in
            XCTAssertTrue(cache.setFont(name: config.fontFamily, size: config.fontSize))
        }
        XCTAssertEqual(colors.first, "255;0;0")
    }

    func testCharactersThatComeLaterAreDrawnAsAllAtOnceAlsoAfterTheAtlasGrowsOrStartsOver() throws {
        // Large, so that the letters soon need more rows than the texture has at first.
        let config = Config(text: "font-size = 150"), session = try newSession()
        func renderer() throws -> (Renderer, MTLCommandQueue) {
            let cache = try RenderCache(ofBuiltApp: config)
            return try (XCTUnwrap(Renderer(cache: cache)), XCTUnwrap(cache.device.makeCommandQueue()))
        }
        let (used, usedQueue) = try renderer()
        // Letters with accents, no two the same, which take more than one row of glyphs in the atlas. For
        // the last screen it starts over, as with another font size.
        let count = Self.grid.cols * (Self.grid.rows - 1), screens = 6, first: UInt32 = 0x100
        XCTAssertEqual(used.cache.atlasTexture.height, RenderCache.firstAtlasRows)
        for screen in 0..<screens {
            if screen == screens - 1 {
                XCTAssertGreaterThan(used.cache.atlasTexture.height, 2 * RenderCache.firstAtlasRows)
                XCTAssertTrue(used.cache.setFont(name: config.fontFamily, size: config.fontSize))
            }
            let letters = (0..<count).compactMap { UnicodeScalar(first + UInt32(screen * count + $0)) }.map { String($0) }.joined()
            session.write("\u{1B}[2J\u{1B}[H\(letters)done\(screen)")
            XCTAssertTrue(session.waitForText("done\(screen)"))
            let (new, newQueue) = try renderer()
            let pictures = try [(used, usedQueue), (new, newQueue)].map { renderer, queue in
                let frame = try draw(session, with: renderer, on: queue)
                frame.commandBuffer.waitUntilCompleted()
                return bytes(of: frame.picture)
            }
            XCTAssertEqual(pictures[0], pictures[1], "screen \(screen)")
        }
    }

    func testTheCursorIsDrawnInItsShape() throws {
        // What each shape covers of its cell: the left, the top, the right, the bottom and the middle. The program picks
        // the shape (DECSCUSR), and a pane without the keyboard shows a hollow box.
        let shapes: [(name: String, style: Int, focused: Bool, covers: [Bool])] = [
            ("block", 2, true, [true, true, true, true, true]),
            ("underline", 4, true, [false, false, false, true, false]),
            ("bar", 6, true, [true, false, false, false, false]),
            ("hollow", 2, false, [true, true, true, true, false]),
        ]
        let config = Config(text: ""), cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache)), session = try newSession()
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        for shape in shapes {
            // The cursor is red (OSC 12), and right after the name.
            session.write("\u{1B}]12;#ff0000\u{1B}\\\u{1B}[\(shape.style) q\u{1B}[2J\u{1B}[H\(shape.name)")
            XCTAssertTrue(session.waitForText(shape.name))
            renderer.focused = shape.focused
            let frame = try draw(session, with: renderer, on: queue)
            frame.commandBuffer.waitUntilCompleted()
            let cell = renderer.cellSize
            let left = renderer.padding.horizontal + shape.name.count * cell.width, top = renderer.padding.top
            let points = [(0, cell.height / 2), (cell.width / 2, 0), (cell.width - 1, cell.height / 2),
                          (cell.width / 2, cell.height - 1), (cell.width / 2, cell.height / 2)]
            XCTAssertEqual(points.map { color(of: frame.picture, x: left + $0.0, y: top + $0.1) == "255;0;0" }, shape.covers, shape.name)
        }
    }

    func testAnEmojiKeepsItsColorsWhateverTheTexts() throws { // #697
        let config = Config(text: ""), cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache)), session = try newSession()
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        // Red squares as blue text on black: plain, inverse, faint, and hidden.
        let styles = ["0", "7", "2", "8"]
        session.write("\u{1B}[2J\u{1B}[H" + styles.map { "\u{1B}[0;\($0);38;2;0;0;255;48;2;0;0;0m🟥" }.joined() + "\u{1B}[0mend")
        XCTAssertTrue(session.waitForText("end"))
        let frame = try draw(session, with: renderer, on: queue)
        frame.commandBuffer.waitUntilCompleted()
        // Red, green and blue in the middle of each, between its two cells.
        let cell = renderer.cellSize
        let colors = styles.indices.map {
            color(of: frame.picture, x: renderer.padding.horizontal + (2 * $0 + 1) * cell.width, y: renderer.padding.top + cell.height / 2)
                .split(separator: ";").compactMap { Int($0) }
        }
        XCTAssertGreaterThan(colors[0][0], colors[0][2])
        XCTAssertEqual(colors[1], colors[0])
        XCTAssertGreaterThan(colors[2][0], colors[2][2])
        XCTAssertGreaterThan(colors[0][0], colors[2][0])
        XCTAssertEqual(colors[3], [0, 0, 0])
    }

    func testAnEmojiFillsItsTwoCellsTheRightWayUp() throws { // #697
        let config = Config(text: ""), cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache)), session = try newSession()
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        // A red square, a flag that is red above white, and one that is blue, white and red from the left. Blanks between them.
        session.write("\u{1B}[2J\u{1B}[H\u{1B}[48;2;0;0;0m🟥 🇮🇩 🇫🇷 \u{1B}[0mend")
        XCTAssertTrue(session.waitForText("end"))
        let frame = try draw(session, with: renderer, on: queue)
        frame.commandBuffer.waitUntilCompleted()
        // The color at a place in the two cells from a column on, from 0 to 1 in each direction.
        let cell = renderer.cellSize
        func color(_ col: Int, _ x: Double, _ y: Double) -> (red: Int, green: Int, blue: Int) {
            let place = (x: renderer.padding.horizontal + col * cell.width + Int(x * Double(2 * cell.width)),
                         y: renderer.padding.top + Int(y * Double(cell.height)))
            let parts = self.color(of: frame.picture, x: place.x, y: place.y).split(separator: ";").compactMap { Int($0) }
            return (parts[0], parts[1], parts[2])
        }
        // Near each edge it is as red as in the middle, so it is neither smaller nor off to a side.
        let near = 0.2, middle = 0.5, far = 0.8
        for (x, y) in [(near, middle), (far, middle), (middle, near), (middle, far)] {
            let edge = color(0, x, y)
            XCTAssertGreaterThan(edge.red, 2 * edge.green, "at \(x), \(y)")
            XCTAssertGreaterThan(edge.red, color(0, middle, middle).red / 2, "at \(x), \(y)")
        }
        for col in [2, 5, 8] { XCTAssertEqual(color(col, 0.25, middle).red, 0, "the blank after it") }
        XCTAssertGreaterThan(color(3, middle, 0.65).green, 2 * color(3, middle, 0.35).green)
        XCTAssertGreaterThan(color(6, near, middle).blue, color(6, near, middle).red)
        XCTAssertGreaterThan(color(6, far, middle).red, color(6, far, middle).blue)
    }

    func testAnUnderlineHasTheColorTheProgramGaveItAndTheOtherLinesTheTexts() throws { // #736
        let config = Config(text: ""), cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache)), session = try newSession()
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        // Blanks of blue text on black, so that they have only their lines, and the line's color and the background's.
        // Half of 254 is a whole number.
        let blue = "0;0;254", black = "0;0;0", red = "254;0;0", halfRed = "127;0;0", given = ";58;2;\(red)"
        let blanks: [(attributes: String, colors: Set<String>)] = [
            ("4", [blue, black]), ("4\(given)", [red, black]), ("4;7", [black, blue]), ("4;7\(given)", [red, blue]),
            ("4;2\(given)", [halfRed, black]), ("9\(given)", [blue, black]), ("53\(given)", [blue, black]),
        ]
        session.write("\u{1B}[2J\u{1B}[H" + blanks.map { "\u{1B}[0;38;2;\(blue);48;2;\(black);\($0.attributes)m " }.joined() + "\u{1B}[0mend")
        XCTAssertTrue(session.waitForText("end"))
        let frame = try draw(session, with: renderer, on: queue)
        frame.commandBuffer.waitUntilCompleted()
        // The colors from the top to the bottom of each, in its middle.
        let cell = renderer.cellSize
        for (col, blank) in blanks.enumerated() {
            let x = renderer.padding.horizontal + col * cell.width + cell.width / 2
            XCTAssertEqual(Set((0..<cell.height).map { color(of: frame.picture, x: x, y: renderer.padding.top + $0) }), blank.colors, blank.attributes)
        }
    }

    func testTheClauseBeingConvertedHasAThickLineAndTheRestHasDots() throws { // #626
        let config = Config(text: ""), cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache)), session = try newSession()
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        let cell = renderer.cellSize, col = "ready".count
        // How many pixels of each column of the cell are not the background. Composed spaces have nothing but their lines.
        func heights(of picture: MTLTexture, col: Int) -> [Int] {
            func pixel(_ col: Int, _ x: Int, _ y: Int) -> String {
                color(of: picture, x: renderer.padding.horizontal + col * cell.width + x, y: renderer.padding.top + y)
            }
            return (0..<cell.width).map { x in (0..<cell.height).filter { pixel(col, x, $0) != pixel(Self.grid.cols - 1, 0, 0) }.count }
        }
        func lines(under selected: NSRange) throws -> [[Int]] {
            let frame = try draw(session, composing: MarkedText("  ", selected: selected), with: renderer, on: queue)
            frame.commandBuffer.waitUntilCompleted()
            return [col, col + 1].map { heights(of: frame.picture, col: $0) }
        }
        let typed = try lines(under: NSRange(location: 2, length: 0))
        let converted = try lines(under: NSRange(location: 0, length: 1))
        let thin = try XCTUnwrap(typed[0].first), thick = try XCTUnwrap(converted[0].first)
        XCTAssertGreaterThan(thin, 0)
        XCTAssertGreaterThan(thick, thin)
        XCTAssertEqual(typed, [[Int]](repeating: [Int](repeating: thin, count: cell.width), count: 2))
        XCTAssertEqual(converted[0], [Int](repeating: thick, count: cell.width))
        XCTAssertEqual(converted[1].min(), 0)
        XCTAssertGreaterThan(try XCTUnwrap(converted[1].max()), 0)
    }

    func testCandidatesGoUnderWhatTheInputMethodAsksForOnceThereIsAFrame() throws { // #626
        let config = Config(text: ""), cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache)), session = try newSession()
        func place(_ location: Int, of text: String) -> [Int]? {
            renderer.cell(at: location, of: MarkedText(text, selected: NSRange(location: 0, length: 0))).map { [$0.col, $0.row] }
        }
        XCTAssertNil(place(0, of: ""))
        try draw(session, with: renderer, on: XCTUnwrap(cache.device.makeCommandQueue())).commandBuffer.waitUntilCompleted()
        // After "ready": the cursor's cell, also for a place that is not in the text, the text's first, and one in the next row.
        XCTAssertEqual(place(NSNotFound, of: ""), [5, 0])
        XCTAssertEqual(place(0, of: "いちらんへ戻らない"), [5, 0])
        XCTAssertEqual(place(5, of: "いちらんへ戻らない"), [2, 1])
    }

    /// Draws a frame of each screen, with the GPU starting on none before all are built, and returns the colors in their
    /// middles. A screen's word is there once all of its text is.
    private func middles(ofFramesOf screens: [(text: String, word: String)],
                         betweenFrames: (RenderCache, Config) -> Void = { _, _ in }) throws -> [String] {
        let config = Config(text: ""), cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache)), session = try newSession()
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        let allBuilt = try XCTUnwrap(cache.device.makeSharedEvent())
        let frames = try screens.enumerated().map { place, screen in
            if place > 0 { betweenFrames(cache, config) }
            session.write(screen.text)
            XCTAssertTrue(session.waitForText(screen.word))
            return try draw(session, with: renderer, on: queue, after: allBuilt)
        }
        allBuilt.signaledValue = 1
        frames.forEach { $0.commandBuffer.waitUntilCompleted() }
        return frames.map { color(of: $0.picture, x: $0.picture.width / 2, y: $0.picture.height / 2) }
    }

    /// Shows what it is sent.
    private func newSession() throws -> TerminalSession {
        let session = try TerminalSession(cols: UInt16(Self.grid.cols), rows: UInt16(Self.grid.rows),
                                          command: "stty raw -echo; printf ready; cat")
        XCTAssertTrue(session.waitForText("ready"))
        return session
    }

    /// The GPU starts on the frame once event is signaled, or at once.
    private func draw(_ session: TerminalSession, composing preedit: MarkedText = MarkedText(), with renderer: Renderer,
                      on queue: MTLCommandQueue, after event: MTLSharedEvent? = nil) throws -> (picture: MTLTexture, commandBuffer: MTLCommandBuffer) {
        let commandBuffer = try XCTUnwrap(queue.makeCommandBuffer())
        if let event { commandBuffer.encodeWaitForEvent(event, value: 1) }
        let picture = try picture(on: renderer.device, of: renderer.pixelSize(cols: Self.grid.cols, rows: Self.grid.rows))
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = picture
        pass.colorAttachments[0].storeAction = .store
        renderer.draw(session: session, preedit: preedit, commandBuffer: commandBuffer, pass: pass, viewport: (picture.width, picture.height))
        commandBuffer.commit()
        return (picture, commandBuffer)
    }

    private func picture(on device: MTLDevice, of size: (width: Int, height: Int)) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.pixelFormat, width: size.width, height: size.height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
    }

    private func bytes(of picture: MTLTexture) -> Data {
        let row = picture.width * 4
        var bytes = Data(count: row * picture.height)
        bytes.withUnsafeMutableBytes {
            picture.getBytes($0.baseAddress!, bytesPerRow: row, from: MTLRegionMake2D(0, 0, picture.width, picture.height), mipmapLevel: 0)
        }
        return bytes
    }

    /// The color of one pixel, as an escape sequence takes it.
    private func color(of picture: MTLTexture, x: Int, y: Int) -> String {
        var pixel = [UInt8](repeating: 0, count: 4)
        picture.getBytes(&pixel, bytesPerRow: picture.width * pixel.count, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
        // The texture has blue first.
        return "\(pixel[2]);\(pixel[1]);\(pixel[0])"
    }
}
