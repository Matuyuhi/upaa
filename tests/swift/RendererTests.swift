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

    /// Draws a frame of each screen, with the GPU starting on none before all are built, and returns the colors in their
    /// middles. A screen's word is there once all of its text is.
    private func middles(ofFramesOf screens: [(text: String, word: String)],
                         betweenFrames: (RenderCache, Config) -> Void = { _, _ in }) throws -> [String] {
        let config = Config(text: "")
        let cache = try RenderCache(ofBuiltApp: config)
        let renderer = try XCTUnwrap(Renderer(cache: cache))
        // Shows what it is sent.
        let session = try TerminalSession(cols: UInt16(Self.grid.cols), rows: UInt16(Self.grid.rows),
                                          command: "stty raw -echo; printf ready; cat")
        XCTAssertTrue(session.waitForText("ready"))
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        let allBuilt = try XCTUnwrap(cache.device.makeSharedEvent())
        let frames = try screens.enumerated().map { place, screen in
            if place > 0 { betweenFrames(cache, config) }
            session.write(screen.text)
            XCTAssertTrue(session.waitForText(screen.word))
            let commandBuffer = try XCTUnwrap(queue.makeCommandBuffer())
            commandBuffer.encodeWaitForEvent(allBuilt, value: 1)
            let picture = try picture(on: cache.device, of: renderer.pixelSize(cols: Self.grid.cols, rows: Self.grid.rows))
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = picture
            pass.colorAttachments[0].storeAction = .store
            renderer.draw(session: session, commandBuffer: commandBuffer, pass: pass, viewport: (picture.width, picture.height))
            commandBuffer.commit()
            return (picture: picture, commandBuffer: commandBuffer)
        }
        allBuilt.signaledValue = 1
        frames.forEach { $0.commandBuffer.waitUntilCompleted() }
        return frames.map { middle(of: $0.picture) }
    }

    private func picture(on device: MTLDevice, of size: (width: Int, height: Int)) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.pixelFormat, width: size.width, height: size.height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
    }

    /// The color in the middle of the picture, as an escape sequence takes it.
    private func middle(of picture: MTLTexture) -> String {
        var pixel = [UInt8](repeating: 0, count: 4)
        picture.getBytes(&pixel, bytesPerRow: picture.width * pixel.count,
                         from: MTLRegionMake2D(picture.width / 2, picture.height / 2, 1, 1), mipmapLevel: 0)
        // The texture has blue first.
        return "\(pixel[2]);\(pixel[1]);\(pixel[0])"
    }
}
