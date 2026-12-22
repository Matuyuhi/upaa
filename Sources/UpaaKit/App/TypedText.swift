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

    /// The start of the text, for one that may be long.
    static func start(of text: String) -> String {
        let start = text.unicodeScalars.prefix(shownScalars)
        return visible(String(start)) + (start.endIndex < text.unicodeScalars.endIndex ? "…" : "")
    }

    static func visible(_ text: String) -> String {
        var shown = ""
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            switch scalar.value {
            case ..<firstPrintable: shown += "^" + String(Character(UnicodeScalar(UInt8(scalar.value + caretOffset))))
            case delete: shown += "^?"
            case _ where isSeen(scalar) || isShape(scalars[...index]): shown.unicodeScalars.append(scalar)
            default: shown += "<U+" + String(scalar.value, radix: 16, uppercase: true) + ">"
            }
        }
        return shown
    }

    private static func isSeen(_ scalar: Unicode.Scalar) -> Bool {
        !scalar.properties.isDefaultIgnorableCodePoint && !unseen.contains(scalar.properties.generalCategory)
    }

    /// Whether the last of the scalars only picks the shape of the letter or emoji before it (a variation selector, a
    /// joiner, or one after the other), and so shows as part of that. Not after ASCII, whose letters have one shape.
    private static func isShape(_ scalars: ArraySlice<Unicode.Scalar>) -> Bool {
        guard let last = scalars.last?.properties, last.isJoinControl || last.isVariationSelector else { return false }
        var before = scalars.dropLast()
        if last.isJoinControl, before.last?.properties.isVariationSelector == true { before = before.dropLast() }
        return before.last.map { !$0.isASCII && isSeen($0) } ?? false
    }
}
