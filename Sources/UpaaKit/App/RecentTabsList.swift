import AppKit

/// File > Choose from Recent Tabs (#512): a sheet listing the closed tabs, newest first, to open several at once.
enum RecentTabsList {
    private static let widths = (name: CGFloat(360), folder: CGFloat(180))

    /// Shows the sheet on window; onOpen gets the ids of the tabs chosen.
    static func show(on window: NSWindow, tabs: [ClosedTabs.Tab], onOpen: @escaping (Set<UUID>) -> Void,
                     onClose: @escaping () -> Void) -> ListSheet {
        let columns: [(name: String, width: CGFloat)] = [
            (String(localized: "Name"), widths.name), (String(localized: "Folder"), widths.folder), (String(localized: "Date Closed"), 0),
        ]
        let sheet = ListSheet(on: window, columns: columns, placeholder: String(localized: "Search Names and Folders"),
                              openTitle: openTitle, onClose: onClose)
        sheet.fill(tabs.map(row)) { chosen in onOpen(Set(chosen.map { tabs[$0].id })) }
        return sheet
    }

    private static func openTitle(_ count: Int) -> String {
        switch count {
        case 0: String(localized: "Open")
        case 1: String(localized: "Open 1 Tab")
        default: String(localized: "Open \(count) Tabs")
        }
    }

    private static func row(_ tab: ClosedTabs.Tab) -> ListSheet.Row {
        ListSheet.Row(text: tab.title + " " + Chrome.place(tab.cwd)) { column in
            switch column {
            case 0: return RecentTabCell(tab)
            case 1: return Chrome.label(Chrome.place(tab.cwd), size: Chrome.text, color: .secondaryLabelColor)
            default:
                return Chrome.label(tab.closed.formatted(.relative(presentation: .named)), size: Chrome.text,
                                    color: .secondaryLabelColor)
            }
        }
    }
}
