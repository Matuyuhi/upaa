import Foundation

extension ClaudeCode {
    /// A session used before, for File > Open Past Claude Session (#148).
    struct Past {
        let session: String
        /// The name given with /rename, or else Claude Code's title, or else the last message sent; "" with none.
        let title: String
        /// Where it was started.
        let folder: String
        let used: Date
        let transcript: URL
    }
}
