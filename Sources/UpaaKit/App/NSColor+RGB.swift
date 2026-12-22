import AppKit

extension NSColor {
    /// A color from 0xRRGGBB, as the config gives them.
    convenience init(rgb: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat(rgb >> 16 & 0xff) / 255, green: CGFloat(rgb >> 8 & 0xff) / 255, blue: CGFloat(rgb & 0xff) / 255,
                  alpha: alpha)
    }

    /// The color as the config file writes it, #rrggbb.
    var configValue: String {
        let rgb = usingColorSpace(.sRGB) ?? self
        let byte = { (value: CGFloat) in Int((min(max(value, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(rgb.redComponent), byte(rgb.greenComponent), byte(rgb.blueComponent))
    }
}
