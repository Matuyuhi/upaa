import Foundation

/// A text that would be typed into a pane, or given to a program that reads the clipboard, by its lines, for the question
/// before that (TypedLinesView). A newline and a carriage return each end a line. The two together are one line's end, as
/// in a file from Windows, with the carriage return shown as ^M.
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
    /// Whether what comes after the ones shown ends with a Return, as in a long text of upaa send --enter. Not said of a
    /// paste, where every line break is one.
    let endsWithReturn: Bool
    /// How many characters the lines shown have, without their line breaks. nil for files, which are
    /// counted themselves.
    let charactersShown: Int?
    /// Whether each line is a copied file, though the program gets them all in one.
    let areFiles: Bool
    /// How many lines come before the ones shown, and how many characters of the first one shown are left out there: of a
    /// long text that is shown from its end (init(endOf:)).
    private(set) var linesBefore = 0
    private(set) var charactersBefore = 0
    /// Whether what counts is at the end.
    private(set) var startsAtEnd = false

    /// Copied files, by their escaped paths. A line break in a file's name does not end its line.
    init(files: [String]) {
        shown = files.prefix(Self.mostLines).map {
            let (text, unseen) = TypedText.written($0)
            return TypedLine(text: text, unseen: unseen, end: nil)
        }
        linesLeft = files.count - shown.count
        charactersLeft = 0
        endsWithReturn = false
        charactersShown = nil
        areFiles = true
    }

    /// A paste sends a newline as a Return. upaa send keeps it: a shell runs the line at either, but Claude Code only starts
    /// a new line at a newline. A program that reads the clipboard only gets the text, so there a newline has no mark.
    init(_ text: String, keepsNewlines: Bool = false, marksNewlines: Bool = true) {
        var text = text
        // The pasteboard's text may be stored as an NSString, which is slow to go through.
        text.makeContiguousUTF8()
        var rest = text.unicodeScalars[...]
        var shown: [TypedLine] = []
        var room = Self.mostScalars, endsInsideLine = false
        while shown.count < Self.mostLines, room > 0, let line = Self.takeLine(from: &rest, most: room) {
            let (text, unseen) = TypedText.written(String(line.scalars))
            let end: String? = line.end.flatMap {
                guard marksNewlines else { return $0 == "\n" ? nil : TypedText.visible(String($0)) }
                return keepsNewlines && $0 == "\n" ? TypedText.visible("\n") : "↵"
            }
            endsInsideLine = line.end == nil
            shown.append(TypedLine(text: text, unseen: unseen, end: end))
            room -= line.scalars.count
        }
        self.shown = shown
        endsWithReturn = keepsNewlines && rest.last == "\r"
        charactersShown = Self.mostScalars - room
        areFiles = false
        if endsInsideLine {
            linesLeft = 0
            charactersLeft = rest.count
        } else {
            linesLeft = Self.countLines(rest)
            charactersLeft = 0
        }
    }

    /// What a command printed, of which a program is given only what is shown here: the last lines, as they say how it ended.
    /// Blank lines after the last one are left out.
    init(endOf text: String) {
        var lines = text.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false)
        while lines.last?.allSatisfy(\.properties.isWhitespace) == true { lines.removeLast() }
        var kept: [Substring.UnicodeScalarView] = []
        var room = Self.mostScalars
        for line in lines.reversed().prefix(Self.mostLines) {
            guard line.count <= room else {
                // One endless line.
                if kept.isEmpty {
                    kept = [line.suffix(room)]
                    charactersBefore = line.count - room
                    room = 0
                }
                break
            }
            kept.append(line)
            room -= line.count
        }
        shown = kept.reversed().map {
            let (text, unseen) = TypedText.written(String($0))
            return TypedLine(text: text, unseen: unseen, end: nil)
        }
        linesBefore = lines.count - kept.count
        startsAtEnd = true
        linesLeft = 0
        charactersLeft = 0
        endsWithReturn = false
        charactersShown = Self.mostScalars - room
        areFiles = false
    }

    /// Takes the next line, or the given number of characters of it, and the line break after it off the text. Returns
    /// it without the line break, and that; nil when nothing is left.
    private static func takeLine(from rest: inout Substring.UnicodeScalarView, most: Int)
        -> (scalars: Substring.UnicodeScalarView, end: Unicode.Scalar?)? {
        guard !rest.isEmpty else { return nil }
        let text = rest
        var end = text.startIndex, count = 0
        while end < text.endIndex, count < most {
            let next = text.index(after: end)
            if text[end] == "\n" || text[end] == "\r" && (next == text.endIndex || text[next] != "\n") {
                rest = text[next...]
                return (text[..<end], text[end])
            }
            end = next
            count += 1
        }
        rest = text[end...]
        return (text[..<end], nil)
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
