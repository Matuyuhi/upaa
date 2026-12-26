import Foundation

/// A line of the Changes panel's diff as it goes into Claude Code's input (#491): @<path>#L<line>, with which Claude Code
/// reads that line of the file by itself once the message is sent (tried with Claude Code 2.1.356).
struct LineMention {
    let line: DiffLine
    /// The repository of the line's file.
    let root: String
    /// Whether the line is of a commit: the file may have changed since, so that its number is another line's now.
    let isPast: Bool

    /// How many characters of the line's own text go with it at most. Claude Code shows a long paste as "[Pasted text]",
    /// and the user is to see what is sent.
    private static let longestText = 200

    /// The text for a Claude Code that works in folder, which it looks for the file from. A line that is not in the file
    /// now, or may not be, goes with its own text. There is a space on both sides, since Claude Code takes an @ for a file
    /// only after one, and what is typed next is not to run into the number. What would not be seen in it is written out
    /// as in the question before a paste, so that a file's name or text brings no line break or control character along.
    func text(in folder: String) -> String {
        let place = path(from: folder) + (line.line.map { "#L\($0)" } ?? "")
        // Without quotes, Claude Code has the path end at a space. The number goes inside them.
        var mention = place.contains(where: \.isWhitespace) ? "@\"\(place)\"" : "@" + place
        // One in the name can end them early or be taken for them: Claude Code would read another file.
        if place.contains("\"") { mention = Self.namingNoFile(mention) }
        let text = line.text.hasPrefix("-") || isPast ? ownText : ""
        return TypedText.visible(" \(mention) " + (text.isEmpty ? "" : "`\(text)` "))
    }

    /// The line's sign and its text without the indentation.
    private var ownText: String {
        let all = line.text.dropFirst().trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\t", with: " ")
        let start = all.count > Self.longestText ? String(all.prefix(Self.longestText)) + "…" : all
        return [line.text.prefix(1).trimmingCharacters(in: .whitespaces), Self.namingNoFile(start)].filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// The text with a backslash before each @ that Claude Code would take for a file to read, which the user did not ask
    /// for: one at the start, after a space, or after a character that is not ASCII, as 、 (tried with Claude Code 2.1.358).
    static func namingNoFile(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<![!-~])@"#, with: #"\\@"#, options: .regularExpression)
    }

    /// The file's path from folder, with .. for each folder to go up.
    private func path(from folder: String) -> String {
        let start = Self.parts(of: folder), end = Self.parts(of: root) + line.file.split(separator: "/").map(String.init)
        let shared = zip(start, end).prefix { $0 == $1 }.count
        return (Array(repeating: "..", count: start.count - shared) + end.dropFirst(shared)).joined(separator: "/")
    }

    /// git and Claude Code may each name a folder through another symbolic link (/tmp and /private/tmp).
    private static func parts(of folder: String) -> [String] {
        URL(fileURLWithPath: folder).resolvingSymlinksInPath().pathComponents
    }
}
