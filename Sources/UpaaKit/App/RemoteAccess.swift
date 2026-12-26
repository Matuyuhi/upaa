import Foundation

/// Whether the upaa command may read, type into and close a tab's panes (#65), and run a command in a new pane when it is
/// called from one of them (#405). Kept in memory only.
enum RemoteAccess: Int {
    case allow, ask, deny
}
