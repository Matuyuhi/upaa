import Foundation

/// A file as programs write it: with a line (#682), <path>:<line>, also with a column after it (:<column>) or with the last
/// line of several (-<line>), or its path alone (#811). The line also as a code host's address has it, <path>#L<line>, and
/// the path also after the mark of a mention, @<path> (#816), or before a heading, <path>#<heading> (#820), which is a
/// part of what was printed for the file (#826).
struct FilePlace: Equatable {
    /// All of it as printed.
    let text: String
    /// The file as printed: from /, from the home folder (~/), as a file link (file:///), or relative to a folder.
    let path: String
    /// Nil for a path alone.
    let line: Int?

    /// Where a line's number stands, with what may follow it: after a colon, or as GitHub and GitLab write it in an address
    /// (#L12, #L12C5, #L12-L20, #L12-20). Not a longer number, nor one that goes on as a word (:8px).
    private static let number = try! NSRegularExpression(
        pattern: "(?::([0-9]{1,9})(?:[:-][0-9]{1,9})?|#L([0-9]{1,9})(?:C[0-9]{1,9})?(?:-L?[0-9]{1,9}(?:C[0-9]{1,9})?)?)(?![0-9A-Za-z_])")
    /// What a path often comes right after.
    private static let openers: Set<Character> = ["(", "[", "{", "=", ",", ";", "'", "*", "「", "『", "（", "【"]
    /// What Claude Code writes before a file that it names (@docs/testing.md).
    private static let mention: Character = "@"
    /// What a heading in a file comes after (README.md#install). One of the marks in end.
    private static let heading: Character = "#"
    /// Where a path alone or a heading after it ends: before what closes or goes on after it in a sentence, before a
    /// heading in the file (README.md#install), full stops that no name goes on after, or the word's end.
    private static let closing = "[()\\]\\},;:#'*!?」』）】、。]|(?<!\\.)\\.+(?![0-9A-Za-z_./])|$"
    /// Where a path alone may end: as above, or where other text follows ASCII text (main.swiftです).
    private static let end = try! NSRegularExpression(pattern: closing + "|(?<=[\\x00-\\x7F])[^\\x00-\\x7F]")
    /// Where a heading ends. Other text does not end it, as a heading can have both (README.md#API仕様).
    private static let headingClose = try! NSRegularExpression(pattern: closing)
    /// How many starts and ends of a path alone are tried, those nearest to the pointer.
    private static let mostEdges = 8
    /// How many characters before a number, or on each side of the pointer, are looked at for a path.
    private static let longestPath = Int(PATH_MAX)
    /// How many places are given at most, since each is looked for on the disk as the pointer moves.
    private static let most = 64
    private static let home = "~/", fileLink = "file://"

    /// The places that word may have been printed for, in the order to look for their files; with a pointer, those it is on,
    /// and after them the paths alone there. Without one, word is a hyperlink's target, which no path alone is looked for in.
    /// What stands before a path may be a part of its name or not (app/[id]/page.tsx:3, Update(main.swift:3)), so for each
    /// number the longest path comes first, then those that start after an opening mark, where ASCII text follows other
    /// text (エラーはmain.swift:3), or after the mark of a mention.
    static func written(in word: String, at pointer: String.Index?) -> [FilePlace] {
        var places: [FilePlace] = []
        let offset = pointer?.utf16Offset(in: word)
        number.enumerateMatches(in: word, range: NSRange(word.startIndex..., in: word)) { match, _, stop in
            // From here on, a path that the pointer is on would be too long.
            if let match, let offset, match.range.location - offset > longestPath {
                stop.pointee = true
                return
            }
            guard let match, let all = Range(match.range, in: word),
                  let digits = Range(match.range(at: 1), in: word) ?? Range(match.range(at: 2), in: word),
                  let line = Int(word[digits]), line > 0 else { return }
            let place = pointer ?? all.lowerBound
            guard place < all.upperBound else { return }
            for start in word[..<all.lowerBound].suffix(longestPath).indices where start <= place && isStart(start, of: word) {
                places.append(FilePlace(text: String(word[start..<all.upperBound]), path: String(word[start..<all.lowerBound]), line: line))
            }
            if places.count >= most { stop.pointee = true }
        }
        if let pointer { places += paths(in: word, at: pointer) }
        return Array(places.prefix(most))
    }

    /// The paths alone that the pointer is on, the longest first, then those whose heading it is on (#826).
    private static func paths(in word: String, at pointer: String.Index) -> [FilePlace] {
        let before = word[...pointer].suffix(longestPath)
        let starts = before.indices.reversed().lazy.filter { isStart($0, of: word) }.prefix(mostEdges)
        let after = word[word.index(after: pointer)...].prefix(longestPath)
        let ends = end.matches(in: word, options: .withTransparentBounds, range: NSRange(after.startIndex..<after.endIndex, in: word))
            .prefix(mostEdges).compactMap { Range($0.range, in: word)?.lowerBound }
        // The marks of the headings that the pointer is on, the nearest first.
        let marks = Array(before.indices.reversed().lazy.filter { word[$0] == heading }.prefix(mostEdges))
            .filter { pointer < headingEnd(after: $0, in: word) }
        let named: [FilePlace] = starts.reversed().flatMap { start in ends.reversed().map { place(from: start, to: $0, in: word) } }
        let headed: [FilePlace] = starts.reversed().flatMap { start in
            marks.filter { start < $0 }.map { place(from: start, to: $0, in: word) }
        }
        return (named + headed).filter { isNamedAsFile($0.path) }
    }

    /// The path alone from start to end, printed with the heading after it when end is the mark of one.
    private static func place(from start: String.Index, to end: String.Index, in word: String) -> FilePlace {
        let path = String(word[start..<end])
        guard end < word.endIndex, word[end] == heading else { return FilePlace(text: path, path: path, line: nil) }
        return FilePlace(text: String(word[start..<headingEnd(after: end, in: word)]), path: path, line: nil)
    }

    /// Where the heading after mark ends.
    private static func headingEnd(after mark: String.Index, in word: String) -> String.Index {
        let rest = word[word.index(after: mark)...].prefix(longestPath)
        let found = headingClose.firstMatch(in: word, range: NSRange(rest.startIndex..<rest.endIndex, in: word))
        return found.flatMap { Range($0.range, in: word)?.lowerBound } ?? rest.endIndex
    }

    /// Whether a path alone has a folder or an extension. Without either, a word of a sentence would be a file too:
    /// "license" is the file LICENSE to macOS.
    private static func isNamedAsFile(_ path: String) -> Bool { path.contains("/") || path.dropLast().contains(".") }

    /// Whether a path may start at index: at the word's start, where follows(_:in:) says so, or after the mark of a mention
    /// that stands at one of those. Not after a mark inside a word (me@example.com).
    private static func isStart(_ index: String.Index, of word: String) -> Bool {
        guard index > word.startIndex else { return true }
        let before = word.index(before: index)
        return follows(index, in: word) || word[before] == mention && (before == word.startIndex || follows(before, in: word))
    }

    /// Whether what is at index, which is not the word's start, comes after an opening mark, or is ASCII text after other text.
    private static func follows(_ index: String.Index, in word: String) -> Bool {
        let before = word[word.index(before: index)]
        return openers.contains(before) || !before.isASCII && word[index].isASCII
    }

    /// The file, if there is one: a relative path's in the first of the folders that has it.
    func file(in folders: [String]) -> URL? {
        let paths: [String]
        if path.hasPrefix(Self.fileLink) {
            guard let url = URL(string: path), url.isOnThisMac else { return nil }
            paths = [url.path]
        } else if path.hasPrefix(Self.home) {
            paths = [NSHomeDirectory() + path.dropFirst()]
        } else {
            paths = path.hasPrefix("/") ? [path] : folders.map { $0 + "/" + path }
        }
        return paths.lazy.map { URL(fileURLWithPath: $0, isDirectory: false).standardizedFileURL }.first { Self.isFile($0.path) }
    }

    /// Whether a file is there, or a symbolic link to one: not a folder, nor a device, which an editor could read forever.
    private static func isFile(_ path: String) -> Bool {
        var info = stat()
        return stat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
    }
}
