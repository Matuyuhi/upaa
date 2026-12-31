/// A line of the Changes panel's diff.
struct DiffLine: Equatable {
    var text: Substring
    var file: String
    /// The line of the file a click opens it at: a removed line's is the line after it. nil for a file's heading
    /// in the whole diff.
    var line: Int?
    var isHeading: Bool { line == nil }
    /// Whether it is a line of the file, now or before: not a file's heading, a hunk's @@ or git's "\ No newline at end
    /// of file".
    var isInFile: Bool { line != nil && text.first.map { "+- ".contains($0) } ?? true }
}
