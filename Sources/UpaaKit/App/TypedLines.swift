import Foundation

/// A text that would be typed into a pane, by its lines, for the question before that (TypedLinesView). A paste sends each
/// newline and each carriage return as a Return, and a shell runs a line at either when upaa send types it, so either ends
/// a line. The two together are one line's end, as in a file from Windows, with the carriage return shown as ^M.
struct TypedLines {
    /// How many lines of a long text are shown.
    private static let mostLines = 200
    /// How many characters are shown in all those lines together, so that one endless line does not hold upaa up.
    private static let mostScalars = 20_000

    let shown: [TypedLine]
    /// How many lines come after the ones shown.
    let linesLeft: Int
    /// How many characters come after the ones shown, when those stop inside a line.
    let charactersLeft: Int

    init(_ text: String) {
        var text = text
        // The pasteboard's text may be stored as an NSString, which is slow to go through.
        text.makeContiguousUTF8()
        var rest = text.unicodeScalars[...]
        var shown: [TypedLine] = []
        var room = Self.mostScalars
        while shown.count < Self.mostLines, room > 0, let line = Self.takeLine(from: &rest, most: room) {
            let (text, unseen) = TypedText.written(String(line.scalars))
            shown.append(TypedLine(text: text, unseen: unseen, pressesReturn: line.isEnded))
            room -= line.scalars.count
        }
        self.shown = shown
        if shown.last?.pressesReturn == false {
            linesLeft = 0
            charactersLeft = rest.count
        } else {
            linesLeft = Self.countLines(rest)
            charactersLeft = 0
        }
    }

    /// Takes the next line, or the given number of characters of it, and the line break after it off the text. Returns
    /// it without the line break, and whether there was one; nil when nothing is left.
    private static func takeLine(from rest: inout Substring.UnicodeScalarView, most: Int)
        -> (scalars: Substring.UnicodeScalarView, isEnded: Bool)? {
        guard !rest.isEmpty else { return nil }
        let text = rest
        var end = text.startIndex, count = 0
        while end < text.endIndex, count < most {
            let next = text.index(after: end)
            if text[end] == "\n" || text[end] == "\r" && (next == text.endIndex || text[next] != "\n") {
                rest = text[next...]
                return (text[..<end], true)
            }
            end = next
            count += 1
        }
        rest = text[end...]
        return (text[..<end], false)
    }

    /// How many lines takeLine would take, counted by bytes, which is many times as fast in a text of millions.
    private static func countLines(_ text: Substring.UnicodeScalarView) -> Int {
        let newline = UInt8(ascii: "\n"), carriageReturn = UInt8(ascii: "\r")
        var count = 0, last = newline
        for byte in Substring(text).utf8 {
            if byte == newline || last == carriageReturn { count += 1 }
            last = byte
        }
        return last == newline ? count : count + 1
    }
}
