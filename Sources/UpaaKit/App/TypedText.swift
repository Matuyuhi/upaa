/// Text that would be typed into a pane, as the questions before that show it.
enum TypedText {
    /// How much of the text shows.
    private static let shownScalars = 200
    /// Control characters are below this, and are shown as ^ and the character this much above them (^J for a newline).
    private static let firstPrintable: UInt32 = 0x20
    private static let caretOffset: UInt32 = 0x40
    /// DEL, shown as ^?.
    private static let delete: UInt32 = 0x7f
    /// Others that show nothing, or that change how what is around them reads, are shown by number, as <U+200B>.
    private static let unseen: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
    /// Part of an emoji when after one: what asks for its picture in color, and what joins two into one.
    private static let emojiParts: Set<Unicode.Scalar> = ["\u{FE0F}", "\u{200D}"]

    /// The start of the text, with the characters that would not be seen shown as ^J or <U+200B> and the like.
    static func visible(_ text: String) -> String {
        var shown = ""
        var inEmoji = false
        for scalar in text.unicodeScalars.prefix(shownScalars) {
            if inEmoji, emojiParts.contains(scalar) {
                shown.unicodeScalars.append(scalar)
                continue
            }
            inEmoji = !scalar.isASCII && scalar.properties.isEmoji
            switch scalar.value {
            case ..<firstPrintable: shown += "^" + String(Character(UnicodeScalar(UInt8(scalar.value + caretOffset))))
            case delete: shown += "^?"
            case _ where scalar.properties.isDefaultIgnorableCodePoint || unseen.contains(scalar.properties.generalCategory):
                shown += "<U+" + String(scalar.value, radix: 16, uppercase: true) + ">"
            default: shown.unicodeScalars.append(scalar)
            }
        }
        return text.unicodeScalars.count > shownScalars ? shown + "…" : shown
    }
}
