import CoreGraphics
import CoreText
import CUpaaCore
import Foundation
import Metal

/// What every pane drawing with one font at one scale shares (#133): the font and its glyph atlas (in Zig), the atlas's
/// texture and the Metal pipelines. Each glyph is drawn and kept once, however many panes there are. A Renderer keeps
/// only its own pane's cells.
final class RenderCache {
    enum SetupError: Error {
        case font
        case metal(String)
    }

    let device: MTLDevice
    /// The screen scale factor the font is drawn at (2 on Retina).
    let scale: Double
    let handle: OpaquePointer
    let backgroundPipeline: MTLRenderPipelineState
    let glyphPipeline: MTLRenderPipelineState
    /// The atlas as far down as its glyphs reach, which are a few rows of it with most text (#721). A new one when they reach
    /// further, and each time the atlas starts over, so that the frames the GPU has not finished keep the glyphs they were
    /// built with (#622).
    private(set) var atlasTexture: MTLTexture
    private var atlasGeneration: UInt64 = 0, atlasClears: UInt64 = 0
    /// The rows of the texture that are as they stay until the atlas starts over.
    private var finishedRows = 0
    /// How many rows the texture has at first. It doubles from there.
    static let firstAtlasRows = 256
    /// Size of one cell (pixels).
    private(set) var cellSize: (width: Int, height: Int)
    /// Size of one cell in points, the same on every screen.
    var cellPoints: CGSize { CGSize(width: Double(cellSize.width) / scale, height: Double(cellSize.height) / scale) }
    /// From the top of the cell to the underline, the thickness of the lines, and from the top of the cell to the line
    /// through the text (pixels).
    private(set) var lines: SIMD3<Float>
    /// From the top of the cell to the baseline (pixels).
    private(set) var baseline: Int
    /// The font in points, for text AppKit lays over the cells (Look Up).
    private(set) var font: CTFont

    /// fontName is the font, then its fallbacks, one per line. fontSize is in points. shaders is the app that has them.
    init(device: MTLDevice, fontName: String, fontSize: Double, scale: Double, shaders: Bundle) throws {
        guard let handle = upaa_font_new(fontName, fontSize * scale) else { throw SetupError.font }
        self.handle = handle
        self.device = device
        self.scale = scale
        let metrics = Self.metrics(handle)
        cellSize = metrics.cell
        lines = metrics.lines
        baseline = metrics.baseline
        font = Self.font(name: fontName, size: fontSize)

        let library: MTLLibrary
        do {
            library = try device.makeDefaultLibrary(bundle: shaders)
        } catch {
            upaa_font_free(handle)
            throw SetupError.metal("failed to read default.metallib: \(error)")
        }

        func pipeline(_ name: String, blending: Bool) throws -> MTLRenderPipelineState {
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "\(name)_vertex")
            descriptor.fragmentFunction = library.makeFunction(name: "\(name)_fragment")
            let attachment = descriptor.colorAttachments[0]!
            attachment.pixelFormat = Renderer.pixelFormat
            if blending {
                attachment.isBlendingEnabled = true
                attachment.sourceRGBBlendFactor = .sourceAlpha
                attachment.destinationRGBBlendFactor = .oneMinusSourceAlpha
                attachment.sourceAlphaBlendFactor = .one
                attachment.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            return try device.makeRenderPipelineState(descriptor: descriptor)
        }

        do {
            backgroundPipeline = try pipeline("background", blending: false)
            glyphPipeline = try pipeline("glyph", blending: true)
            guard let texture = Self.atlasTexture(on: device) else {
                throw SetupError.metal("failed to create atlas texture")
            }
            atlasTexture = texture
        } catch {
            upaa_font_free(handle)
            throw error
        }
    }

    deinit {
        upaa_font_free(handle)
    }

    /// Changes the font for every pane drawing with it (names and size as for init). Returns false, keeping the old
    /// font, if it cannot be found.
    func setFont(name: String, size: Double) -> Bool {
        guard upaa_font_set(handle, name, size * scale) else { return false }
        (cellSize, lines, baseline) = Self.metrics(handle)
        font = Self.font(name: name, size: size)
        return true
    }

    /// Copies the rows of the atlas that a frame added to since the last copy into the texture: a new character adds to one
    /// row of glyphs.
    func uploadAtlas(generation: UInt64) {
        guard generation != atlasGeneration else { return }
        atlasGeneration = generation
        let clears = upaa_font_atlas_clears(handle), rows = upaa_font_atlas_rows(handle)
        if clears != atlasClears || rows.end > atlasTexture.height {
            finishedRows = 0
            if let texture = Self.atlasTexture(on: device, rows: Int(rows.end)) {
                atlasTexture = texture
                atlasClears = clears
            }
        }
        let size = atlasTexture.width, end = min(Int(rows.end), atlasTexture.height)
        guard end > finishedRows else { return }
        atlasTexture.replace(
            region: MTLRegionMake2D(0, finishedRows, size, end - finishedRows),
            mipmapLevel: 0,
            withBytes: upaa_font_atlas_pixels(handle) + finishedRows * size,
            bytesPerRow: size)
        finishedRows = Int(rows.open)
    }

    /// A texture as wide as the atlas, with room for its first so many rows.
    private static func atlasTexture(on device: MTLDevice, rows: Int = firstAtlasRows) -> MTLTexture? {
        let size = Int(upaa_font_atlas_size())
        var height = firstAtlasRows
        while height < rows { height *= 2 }
        return device.makeTexture(descriptor: .texture2DDescriptor(
            pixelFormat: .r8Unorm, width: size, height: min(height, size), mipmapped: false))
    }

    private static func metrics(_ handle: OpaquePointer) -> (cell: (width: Int, height: Int), lines: SIMD3<Float>, baseline: Int) {
        let metrics = upaa_font_metrics(handle)
        return ((Int(metrics.cell_width), Int(metrics.cell_height)),
                SIMD3(Float(metrics.underline_offset), Float(metrics.underline_thickness), Float(metrics.strikethrough_offset)),
                Int(metrics.baseline))
    }

    /// The first of the names (the font, then its fallbacks, one per line).
    private static func font(name: String, size: Double) -> CTFont {
        CTFontCreateWithName(String(name.prefix { $0 != "\n" }) as CFString, size, nil)
    }
}
