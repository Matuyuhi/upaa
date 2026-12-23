import AppKit

/// File > Open Past Claude Session (#148): a sheet listing the Claude Code sessions used before, newest first.
enum PastSessions {
    /// How many sessions are listed, newest first: each is a transcript read in part.
    private static let limit = 200
    private static let widths = (title: CGFloat(360), folder: CGFloat(180))

    /// Shows the sheet on window, leaving out the sessions running; onOpen gets the one picked.
    static func show(on window: NSWindow, running: Set<String>, onOpen: @escaping (ClaudeCode.Past) -> Void,
                     onClose: @escaping () -> Void) -> ListSheet {
        let columns: [(name: String, width: CGFloat)] = [
            (String(localized: "Title"), widths.title), (String(localized: "Folder"), widths.folder), (String(localized: "Last Used"), 0),
        ]
        let sheet = ListSheet(on: window, columns: columns, placeholder: String(localized: "Search Titles and Folders"),
                              onClose: onClose)
        // Reading the transcripts takes a moment, off the main thread.
        DispatchQueue.global(qos: .userInitiated).async { [weak sheet] in
            let found = ClaudeCode.pastSessions(limit: Self.limit).filter { !running.contains($0.session) }
            DispatchQueue.main.async { sheet?.fill(found.map(Self.row)) { onOpen(found[$0[0]]) } }
        }
        return sheet
    }

    private static func row(_ past: ClaudeCode.Past) -> ListSheet.Row {
        ListSheet.Row(text: past.title + " " + Chrome.place(past.folder)) { column in
            switch column {
            case 0:
                let title = past.title.isEmpty ? String(localized: "Untitled") : past.title
                return Chrome.label(title.replacingOccurrences(of: "\n", with: " "), size: Chrome.text)
            case 1: return Chrome.label(Chrome.place(past.folder), size: Chrome.text, color: .secondaryLabelColor)
            default:
                return Chrome.label(past.used.formatted(.relative(presentation: .named)), size: Chrome.text,
                                    color: .secondaryLabelColor)
            }
        }
    }
}
