import AppKit
@testable import UpaaKit

extension NSView {
    /// The color as this view shows it, in light or dark mode, without its opacity.
    func shade(of color: NSColor) -> String {
        var shade = ""
        effectiveAppearance.performAsCurrentDrawingAppearance { shade = color.configValue }
        return shade
    }
}
