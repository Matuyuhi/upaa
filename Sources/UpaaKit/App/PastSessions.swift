import AppKit

/// File > Open Past Claude Session (#148): a sheet listing the Claude Code sessions used before, newest first.
enum PastSessions {
    /// How many sessions are listed, newest first: each is a transcript read in part.
    private static let limit = 200

    /// Shows the sheet on window, with the sessions running marked, those in the window apart from the others; onOpen gets
    /// the one picked.
    static func show(on window: NSWindow, running: Set<String>, here: Set<String>, onOpen: @escaping (ClaudeCode.Past) -> Void,
                     onClose: @escaping () -> Void) -> ListSheet {
        let columns = [String(localized: "Title"), String(localized: "Folder"), String(localized: "Last Used")]
        let sheet = ListSheet(on: window, columns: columns, placeholder: String(localized: "Search Titles, Folders and Conversations"),
                              onClose: onClose)
        // Reading the transcripts takes a moment, off the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak sheet] in
            let found = ClaudeCode.pastSessions(limit: Self.limit)
            let rows = found.map { past in
                Self.row(past, tab: here.contains(past.session) ? String(localized: "In a tab of this window.")
                    : running.contains(past.session) ? String(localized: "In a tab of another window.") : nil)
            }
            DispatchQueue.main.async {
                sheet?.fill(rows, conversations: ConversationSearch(found.map(\.transcript))) { onOpen(found[$0[0]]) }
            }
        }
        return sheet
    }

    private static func row(_ past: ClaudeCode.Past, tab: String?) -> ListSheet.Row {
        ListSheet.Row(text: past.title + " " + Chrome.place(past.folder), view: { column in
            switch column {
            case 0:
                let title = past.title.isEmpty ? String(localized: "Untitled") : past.title
                return Chrome.label(title.replacingOccurrences(of: "\n", with: " "), size: Chrome.text)
            case 1: return Chrome.label(Chrome.place(past.folder), size: Chrome.text, color: .secondaryLabelColor)
            default:
                if tab != nil { return OpenMark() }
                return Chrome.label(past.used.formatted(.relative(presentation: .named)), size: Chrome.text,
                                    color: .secondaryLabelColor)
            }
        }, tab: tab)
    }
}
