/// A line of the Changes panel's diff.
struct DiffLine: Equatable {
    var text: Substring
    var file: String
    /// The line of the file a click opens it at: a removed line's is the line after it. nil for a file's heading
    /// in the whole diff.
    var line: Int?
}
