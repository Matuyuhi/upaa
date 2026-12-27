import Foundation

/// A folder of its own with transcripts of what was said, for the tests that look in conversations.
struct TranscriptFolder {
    let url: URL

    init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-transcripts-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// A transcript in which the user said each of the texts, with what follows them as it is.
    func transcript(_ name: String, _ said: [String], then rest: String = "") throws -> URL {
        let file = url.appendingPathComponent(name)
        try (said.map(Self.line).joined() + rest).write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    static func line(_ text: String) -> String {
        #"{"type":"user","message":{"role":"user","content":"\#(text)"}}"# + "\n"
    }
}
