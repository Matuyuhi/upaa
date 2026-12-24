import Metal
import XCTest
@testable import UpaaKit

final class RendererTests: XCTestCase {
    private static let grid = (cols: 12, rows: 4)

    func testAFrameKeepsItsCellsWhileTheNextOneIsBuilt() throws { // #620
        let cache = try RenderCache(ofBuiltApp: Config(text: ""))
        let renderer = try XCTUnwrap(Renderer(cache: cache))
        // Shows what it is sent.
        let session = try TerminalSession(cols: UInt16(Self.grid.cols), rows: UInt16(Self.grid.rows),
                                          command: "stty raw -echo; printf ready; cat")
        XCTAssertTrue(session.waitForText("ready"))
        let queue = try XCTUnwrap(cache.device.makeCommandQueue())
        // Keeps the GPU from starting on either frame before both are built.
        let bothBuilt = try XCTUnwrap(cache.device.makeSharedEvent())
        let colors = ["255;0;0", "0;0;255"]
        let frames = try colors.map { color in
            // Fills the screen with the color, and writes it at the top.
            session.write("\u{1B}[48;2;\(color)m\u{1B}[2J\u{1B}[H\(color)")
            XCTAssertTrue(session.waitForText(color))
            let commandBuffer = try XCTUnwrap(queue.makeCommandBuffer())
            commandBuffer.encodeWaitForEvent(bothBuilt, value: 1)
            let picture = try picture(on: cache.device, of: renderer.pixelSize(cols: Self.grid.cols, rows: Self.grid.rows))
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = picture
            pass.colorAttachments[0].storeAction = .store
            renderer.draw(session: session, commandBuffer: commandBuffer, pass: pass, viewport: (picture.width, picture.height))
            commandBuffer.commit()
            return (picture: picture, commandBuffer: commandBuffer)
        }
        bothBuilt.signaledValue = 1
        frames.forEach { $0.commandBuffer.waitUntilCompleted() }
        XCTAssertEqual(frames.map { middle(of: $0.picture) }, colors)
    }

    private func picture(on device: MTLDevice, of size: (width: Int, height: Int)) throws -> MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: Renderer.pixelFormat, width: size.width, height: size.height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
    }

    /// The color in the middle of the picture, as the test writes it.
    private func middle(of picture: MTLTexture) -> String {
        var pixel = [UInt8](repeating: 0, count: 4)
        picture.getBytes(&pixel, bytesPerRow: picture.width * pixel.count,
                         from: MTLRegionMake2D(picture.width / 2, picture.height / 2, 1, 1), mipmapLevel: 0)
        // The texture has blue first.
        return "\(pixel[2]);\(pixel[1]);\(pixel[0])"
    }
}
