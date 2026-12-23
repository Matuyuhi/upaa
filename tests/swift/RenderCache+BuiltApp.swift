import Metal
import XCTest
@testable import UpaaKit

extension RenderCache {
    /// The config's font at scale 1, with the shaders of the app, which scripts/test.sh builds before it runs these tests.
    convenience init(ofBuiltApp config: Config) throws {
        let checkout = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let app = try XCTUnwrap(Bundle(url: checkout.appendingPathComponent("build/upaa.app")), "build upaa.app first")
        try self.init(device: try XCTUnwrap(MTLCreateSystemDefaultDevice()), fontName: config.fontFamily,
                      fontSize: config.fontSize, scale: 1, shaders: app)
    }
}
