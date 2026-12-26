import AppKit

/// The lines of a text that would be typed into a pane, or read by a program (#690), in a box under the question before that
/// (#506): each with its number and a mark for its line break. A long line wraps, and a long text scrolls, with the
/// keyboard too (#526). What the box leaves out is said below it.
final class TypedLinesView: NSView {
    /// The sizes of the picture the user chose (#506).
    private static let width: CGFloat = 332
    private static let rowHeight: CGFloat = 18
    /// How many rows the box grows to before it scrolls.
    private static let mostRows: CGFloat = 10
    /// The space over the first row and under the last one.
    private static let padding: CGFloat = 6
    /// Where the numbers end, where the text begins, and how far from the box's end it wraps, clear of the scroller.
    private static let numberEnd: CGFloat = 24
    private static let textStart: CGFloat = 34
    private static let textEnd: CGFloat = 16
    private static let noteGap: CGFloat = 6
    private static let gapBeforeMark = "\u{2009}"
    /// The keys that scroll the box, and what each does, as in a text that macOS only shows.
    private static let keys: [NSEvent.SpecialKey: Selector] = [
        .upArrow: #selector(NSResponder.scrollLineUp(_:)), .downArrow: #selector(NSResponder.scrollLineDown(_:)),
        .pageUp: #selector(NSResponder.scrollPageUp(_:)), .pageDown: #selector(NSResponder.scrollPageDown(_:)),
        .home: #selector(NSResponder.scrollToBeginningOfDocument(_:)), .end: #selector(NSResponder.scrollToEndOfDocument(_:)),
    ]

    /// With the older of AppKit's two layouts, which gives the whole text's height at once.
    private let text = NSTextView(usingTextLayoutManager: false)

    init(_ lines: TypedLines) {
        super.init(frame: .zero)
        text.isEditable = false
        // A text that can be selected would take the keyboard from the buttons.
        text.isSelectable = false
        text.drawsBackground = false
        text.textContainerInset = NSSize(width: 0, height: Self.padding)
        text.textContainer?.lineFragmentPadding = 0
        text.autoresizingMask = .width
        text.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        text.setFrameSize(NSSize(width: Self.width, height: 0))
        text.textStorage?.setAttributedString(Self.numbered(lines))
        text.sizeToFit()

        let height = min(text.frame.height, Self.mostRows * Self.rowHeight + 2 * Self.padding)
        var bottom: CGFloat = 0
        if let note = Self.note(lines, scrolls: text.frame.height > height) {
            let label = Chrome.label(note, size: Chrome.smallText, color: .secondaryLabelColor)
            label.setFrameSize(NSSize(width: Self.width, height: label.fittingSize.height))
            addSubview(label)
            bottom = label.frame.height + Self.noteGap
        }
        let box = Fill(.textBackgroundColor, cornerRadius: Chrome.rowRadius)
        box.edge = Chrome.line
        box.frame = NSRect(x: 0, y: bottom, width: Self.width, height: height)
        let scroll = NSScrollView(frame: box.bounds)
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = text
        // VoiceOver reads a question's own texts as it opens, but none inside a scroll area. This makes the text one of
        // the question's, whose lines VoiceOver also goes through one by one.
        scroll.setAccessibilityElement(false)
        text.setAccessibilityRole(.staticText)
        box.addSubview(scroll)
        addSubview(box)
        setFrameSize(NSSize(width: Self.width, height: box.frame.maxY))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The window offers its keys to the views here, whichever of them has the keyboard. The box does not take the keyboard
    /// itself, so that Return, Escape and Space go to the buttons as in any question.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
              let scroll = event.specialKey.flatMap({ Self.keys[$0] })
        else { return super.performKeyEquivalent(with: event) }
        return text.tryToPerform(scroll, with: nil)
    }

    private static func note(_ lines: TypedLines, scrolls: Bool) -> String? {
        guard lines.charactersLeft > 0 || lines.linesLeft > 0 else {
            let count = lines.shown.count
            if lines.areFiles {
                if scrolls { return String(localized: "Files in all: \(count). Scroll to see the rest.") }
                return count > 1 ? String(localized: "Files: \(count). Given as one line, with spaces between.") : nil
            }
            guard scrolls else { return nil }
            if count == 1, let characters = lines.charactersShown {
                return String(localized: "Characters in all: \(characters). Scroll to see the rest.")
            }
            return String(localized: "Lines in all: \(count). Scroll to see the rest.")
        }
        let left = lines.charactersLeft > 0 ? String(localized: "Characters not shown: \(lines.charactersLeft)")
            : String(localized: "Lines not shown: \(lines.linesLeft)")
        return lines.endsWithReturn ? String(localized: "\(left). Then presses Return.") : left
    }

    /// The lines with their numbers and marks, one paragraph each.
    private static func numbered(_ lines: TypedLines) -> NSAttributedString {
        let font = NSFont.monospacedSystemFont(ofSize: Chrome.smallText, weight: .regular)
        let paragraph = NSMutableParagraphStyle()
        paragraph.tabStops = [NSTextTab(textAlignment: .right, location: numberEnd), NSTextTab(textAlignment: .left, location: textStart)]
        paragraph.headIndent = textStart
        paragraph.tailIndent = -textEnd
        paragraph.lineBreakMode = .byCharWrapping
        // Or a line that begins in Arabic or Hebrew would have its number on the right.
        paragraph.baseWritingDirection = .leftToRight
        paragraph.minimumLineHeight = rowHeight
        paragraph.maximumLineHeight = rowHeight
        let faint: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph,
            // A row's extra height goes over its text, which this puts in the middle.
            .baselineOffset: (rowHeight - font.ascender + font.descender) / 2,
        ]
        let plain = faint.merging([.foregroundColor: NSColor.labelColor]) { $1 }

        let all = NSMutableAttributedString()
        for (index, line) in lines.shown.enumerated() {
            all.append(NSAttributedString(string: (index > 0 ? "\n" : "") + "\t\(index + 1)\t", attributes: faint))
            let text = NSMutableAttributedString(string: line.text, attributes: plain)
            for range in line.unseen { text.addAttribute(.foregroundColor, value: Chrome.warning, range: range) }
            all.append(text)
            if let end = line.end { all.append(NSAttributedString(string: gapBeforeMark + end, attributes: faint)) }
        }
        if lines.charactersLeft > 0 { all.append(NSAttributedString(string: "…", attributes: faint)) }
        return all
    }
}
