import AppKit

/// One line of the diff, lineHeight high as in the design. A line wider than the panel wraps, as the panel is too narrow to
/// scroll sideways through. Its text starts past the +, - or space in front and its own indentation, on every row, up
/// to a third of the narrowest panel, so a deep one still leaves room for the text. A line starting with anything
/// else, as @@ or git's "\ No newline at end of file", has no lead. That lead is an indent, not part of the text,
/// with the + or - in a label of its own: as text, its spaces were a place to break, so an indented line whose first
/// word did not fit after them broke there and left its first row empty (#75).
/// A file's heading in the whole diff is its path, in bold.
final class DiffRow: Fill {
    static let lineHeight: CGFloat = 17
    private static let fontSize: CGFloat = 11.5
    private static let inset: CGFloat = 10

    let label = NSTextField(wrappingLabelWithString: "")

    init(_ line: DiffLine) {
        let (text, lead, attributes) = Self.words(of: line)
        let isAdded = !line.isHeading && line.text.hasPrefix("+"), isRemoved = !line.isHeading && line.text.hasPrefix("-")
        super.init(isAdded ? Chrome.addedLine : isRemoved ? Chrome.removedLine : .clear)
        label.attributedStringValue = text
        label.isSelectable = false
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addSubview(label)
        label.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.inset),
            label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.inset),
            label.topAnchor.constraint(equalTo: topAnchor),
            label.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        guard !lead.isEmpty, isAdded || isRemoved else { return }
        let marker = NSTextField(labelWithAttributedString: NSAttributedString(
            string: String(lead.prefix(1)), attributes: attributes.merging([.foregroundColor: isAdded ? Chrome.added : Chrome.removed]) { $1 }))
        addSubview(marker)
        marker.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            marker.leadingAnchor.constraint(equalTo: label.leadingAnchor),
            marker.topAnchor.constraint(equalTo: label.topAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// How high the lines' rows are at a width, all measured with one label, as making a row for each would take longer.
    static func heights(of lines: [DiffLine], width: CGFloat) -> [CGFloat] {
        // Before the panel has a width.
        guard width > 2 * inset else { return lines.map { _ in lineHeight } }
        let measuring = NSTextField(wrappingLabelWithString: "")
        measuring.preferredMaxLayoutWidth = width - 2 * inset
        return lines.map { line in
            measuring.attributedStringValue = words(of: line).text
            return measuring.intrinsicContentSize.height
        }
    }

    private static func words(of line: DiffLine) -> (text: NSAttributedString, lead: Substring, attributes: [NSAttributedString.Key: Any]) {
        let words = line.text
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: line.isHeading ? .semibold : .regular)
        let lead = !line.isHeading && words.first.map { "+- ".contains($0) } == true
            ? words.prefix(1) + words.dropFirst().prefix { $0 == " " || $0 == "\t" } : ""
        let height = NSMutableParagraphStyle()
        height.minimumLineHeight = lineHeight
        height.maximumLineHeight = lineHeight
        // The extra height of a line goes above its text, so the text moves up by half of it to sit in the middle.
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .paragraphStyle: height, .baselineOffset: (lineHeight - font.ascender + font.descender) / 2,
            .foregroundColor: words.hasPrefix("@@") && !line.isHeading ? NSColor.secondaryLabelColor : .labelColor,
        ]
        let style = height.mutableCopy() as! NSMutableParagraphStyle
        style.headIndent = min(NSAttributedString(string: String(lead), attributes: [.font: font]).size().width,
                               Chrome.sidePanelWidth / 3)
        style.firstLineHeadIndent = style.headIndent
        // A line with nothing after its lead keeps a space, so it is still one line high.
        let body = words.dropFirst(lead.count)
        return (NSAttributedString(string: body.isEmpty ? " " : String(body),
                                   attributes: attributes.merging([.paragraphStyle: style]) { $1 }), lead, attributes)
    }
}
