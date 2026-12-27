import AppKit
enum Chrome {
    static let smallText: CGFloat = 11, text: CGFloat = 12, largeText: CGFloat = 13, dotGap: CGFloat = 6
    static func label(_ t: String, size: CGFloat, weight: NSFont.Weight = .regular, color: NSColor = .labelColor) -> NSTextField {
        let l = NSTextField(labelWithString: t); l.font = .systemFont(ofSize: size, weight: weight); l.textColor = color
        l.lineBreakMode = .byTruncatingMiddle; l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); return l
    }
    static func spacer() -> NSView { let v = NSView(); v.setContentHuggingPriority(.init(1), for: .horizontal); return v }
}
