import Foundation

/// Text that would be typed into a pane, as the question before that shows it: characters that would not be seen in it
/// show as ^J or <U+200B> and the like.
enum TypedText {
    /// How much of a text start(of:) shows.
    private static let shownScalars = 200
    /// Control characters are below this, and are shown as ^ and the character this much above them (^J for a newline).
    private static let firstPrintable: UInt32 = 0x20
    private static let caretOffset: UInt32 = 0x40
    /// DEL, shown as ^?.
    private static let delete: UInt32 = 0x7f
    /// Others that show nothing, or that change how what is around them reads.
    private static let unseen: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
    /// The selectors for an emoji as text and in color. The others are for ideographs.
    private static let emojiSelectors: Set<Unicode.Scalar> = ["\u{fe0e}", "\u{fe0f}"]
    /// The blocks from Arabic to Myanmar, with the scripts of India between, where a joiner changes the letters beside it.
    private static let joiningScripts: ClosedRange<UInt32> = 0x0600...0x109f

    /// The start of the text, for one that may be long, and how much of it is left out.
    static func start(of text: String) -> String {
        let start = visible(String(text.unicodeScalars.prefix(shownScalars)))
        let left = text.unicodeScalars.count - shownScalars
        return left > 0 ? start + "…\n" + String(localized: "Characters not shown: \(left)") : start
    }

    static func visible(_ text: String) -> String {
        written(text).text
    }

    /// The text with the characters that would not be seen written out, and where in it those are.
    static func written(_ text: String) -> (text: String, unseen: [NSRange]) {
        var shown = "", length = 0, unseen: [NSRange] = []
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            let name: String
            switch scalar.value {
            case ..<firstPrintable: name = "^" + String(Character(UnicodeScalar(UInt8(scalar.value + caretOffset))))
            case delete: name = "^?"
            case _ where isSeen(scalar) || isShape(scalars, at: index):
                shown.unicodeScalars.append(scalar)
                length += UTF16.width(scalar)
                continue
            default: name = "<U+" + String(scalar.value, radix: 16, uppercase: true) + ">"
            }
            shown += name
            unseen.append(NSRange(location: length, length: name.utf16.count))
            length += name.utf16.count
        }
        return (shown, unseen)
    }

    private static func isSeen(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isDefaultIgnorableCodePoint && !unseen.contains(scalar.properties.generalCategory)
    }

    /// Whether the one at index only picks the shape of what is around it, and so shows as part of that: a selector after
    /// an emoji or an ideograph, or a joiner between two emoji, or two characters of a script that joins its letters.
    private static func isShape(_ scalars: [Unicode.Scalar], at index: Int) -> Bool {
        guard index > 0 else { return false }
        let scalar = scalars[index].properties, before = scalars[index - 1]
        if scalar.isVariationSelector {
            return emojiSelectors.contains(scalars[index]) ? isEmoji(before) : before.properties.isIdeographic
        }
        guard scalar.isJoinControl, index + 1 < scalars.count else { return false }
        let after = scalars[index + 1]
        if joiningScripts.contains(before.value) { return joiningScripts.contains(after.value) }
        let joined = before.properties.isVariationSelector && index > 1 ? scalars[index - 2] : before
        return isEmoji(joined) && isEmoji(after)
    }

    /// Leaves out the ASCII digits, which count as emoji for the keycaps.
    private static func isEmoji(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.isASCII && scalar.properties.isEmoji
    }
}
