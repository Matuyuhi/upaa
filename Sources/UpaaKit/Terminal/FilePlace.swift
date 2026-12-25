import Foundation

/// A line of a file as programs write it (#682): <path>:<line>, also with a column after it (:<column>), or with the last
/// line of several (-<line>).
struct FilePlace: Equatable {
    /// All of it as printed.
    let text: String
    /// The file as printed: from /, from the home folder (~/), as a file link (file:///), or relative to a folder.
    let path: String
    let line: Int

    /// Where a line's number stands, with what may follow it. Not a longer number, nor one that goes on as a word (:8px).
    private static let number = try! NSRegularExpression(pattern: ":([0-9]{1,9})(?:[:-][0-9]{1,9})?(?![0-9A-Za-z_])")
    /// What a path often comes right after.
    private static let openers: Set<Character> = ["(", "[", "{", "=", ",", ";", "'", "*", "「", "『", "（", "【"]
    /// How many characters before a number are looked at for its path.
    private static let longestPath = Int(PATH_MAX)
    /// How many places are given at most, since each is looked for on the disk as the pointer moves.
    private static let most = 64
    private static let home = "~/", fileLink = "file://"

    /// The places that word may have been printed for, in the order to look for their files; with a pointer, those it is on.
    /// What stands before a path may be a part of its name or not (app/[id]/page.tsx:3, Update(main.swift:3)), so for each
    /// number the longest path comes first, then those that start after an opening mark, or where ASCII text follows other
    /// text (エラーはmain.swift:3).
    static func written(in word: String, at pointer: String.Index?) -> [FilePlace] {
        var places: [FilePlace] = []
        let offset = pointer?.utf16Offset(in: word)
        number.enumerateMatches(in: word, range: NSRange(word.startIndex..., in: word)) { match, _, stop in
            // From here on, a path that the pointer is on would be too long.
            if let match, let offset, match.range.location - offset > longestPath {
                stop.pointee = true
                return
            }
            guard let match, let all = Range(match.range, in: word), let digits = Range(match.range(at: 1), in: word),
                  let line = Int(word[digits]), line > 0 else { return }
            let place = pointer ?? all.lowerBound
            guard place < all.upperBound else { return }
            for start in word[..<all.lowerBound].suffix(longestPath).indices where start <= place && isStart(start, of: word) {
                places.append(FilePlace(text: String(word[start..<all.upperBound]), path: String(word[start..<all.lowerBound]), line: line))
            }
            if places.count >= most { stop.pointee = true }
        }
        return Array(places.prefix(most))
    }

    private static func isStart(_ index: String.Index, of word: String) -> Bool {
        guard index > word.startIndex else { return true }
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
