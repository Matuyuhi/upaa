import AppKit
import UniformTypeIdentifiers

/// The apps the Changes panel opens a file in at a line (#15), each by its bundle identifier, which the config's editor
/// key names. Any other app, or none, opens the file without the line: the Mac's default app for a file cannot be told one.
enum Editor {
    /// How an app is told the line.
    private enum Way {
        /// Opens scheme://file/<path>:<line>, the app's own address for a file.
        case url(scheme: String)
        /// Starts the app again with --line <line> <path>, as `open -na` does; a JetBrains IDE hands it to the copy that
        /// is already running.
        case lineArgument
        /// Xcode's own command, xed --line <line> <path>.
        case xed
    }

    private static let known: [(id: String, way: Way)] = [
        ("dev.zed.Zed", .url(scheme: "zed")),
        ("com.microsoft.VSCode", .url(scheme: "vscode")),
        ("com.todesktop.230313mzl4w4u92", .url(scheme: "cursor")),
        ("com.apple.dt.Xcode", .xed),
        ("com.google.android.studio", .lineArgument),
        ("com.jetbrains.intellij", .lineArgument),
        ("com.jetbrains.intellij.ce", .lineArgument),
        ("com.jetbrains.CLion", .lineArgument),
        ("com.jetbrains.goland", .lineArgument),
        ("com.jetbrains.pycharm", .lineArgument),
        ("com.jetbrains.pycharm.ce", .lineArgument),
        ("com.jetbrains.rustrover", .lineArgument),
        ("com.jetbrains.WebStorm", .lineArgument),
    ]
    private static let xed = URL(fileURLWithPath: "/usr/bin/xed")

    /// The apps above that are on this Mac, with their names, for Settings.
    static var installed: [(id: String, name: String)] {
        known.compactMap { editor in
            NSWorkspace.shared.urlForApplication(withBundleIdentifier: editor.id).map {
                (editor.id, FileManager.default.displayName(atPath: $0.path))
            }
        }
    }

    /// Opens file in the app whose bundle identifier is id, at line when the app is one of the above and line is not nil.
    /// An id that is empty or not on this Mac is the default app, or the Mac's editor for plain text when that one would
    /// run the file.
    static func open(_ file: URL, line: Int?, in id: String) {
        let workspace = NSWorkspace.shared
        guard let app = id.isEmpty ? nil : workspace.urlForApplication(withBundleIdentifier: id) else {
            let target = file.resolvingSymlinksInPath()
            if workspace.isFilePackage(atPath: target.path) {
                workspace.activateFileViewerSelecting([target])
            } else if runs(target) {
                openAsText(target)
            } else {
                workspace.open(file)
            }
            return
        }
        let withoutLine = { workspace.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
        guard let line, let way = known.first(where: { $0.id == id })?.way else { return withoutLine() }
        switch way {
        case .url(let scheme):
            var address = URLComponents()
            address.scheme = scheme
            address.host = "file"
            address.path = "\(file.path):\(line)"
            guard let url = address.url else { return withoutLine() }
            workspace.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
        case .lineArgument:
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.arguments = ["--line", "\(line)", file.path]
            configuration.createsNewApplicationInstance = true
            workspace.openApplication(at: app, configuration: configuration)
        case .xed:
            // xed fails when the command line tools point at something other than Xcode; Xcode then opens the file.
            let process = Process()
            process.executableURL = xed
            process.arguments = ["--line", "\(line)", file.path]
            process.terminationHandler = { if $0.terminationStatus != 0 { DispatchQueue.main.async(execute: withoutLine) } }
            do { try process.run() } catch { withoutLine() }
        }
    }

    /// Opens file in the Mac's editor for plain text, or shows it in Finder when there is none.
    static func openAsText(_ file: URL) {
        let workspace = NSWorkspace.shared
        guard let editor = workspace.urlForApplication(toOpen: .plainText) else {
            return workspace.activateFileViewerSelecting([file])
        }
        workspace.open([file], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }

    /// Whether the default app for file would run it, or go where it points, rather than show what is in it.
    static func runs(_ file: URL) -> Bool {
        let workspace = NSWorkspace.shared
        guard let type = try? file.resourceValues(forKeys: [.contentTypeKey]).contentType,
              let app = workspace.urlForApplication(toOpen: file) else { return false }
        let isOne = { (kinds: [UTType]) in kinds.contains { type.conforms(to: $0) } }
        if isOne([.internetLocation, .internetShortcut, .aliasFile]) { return true }
        // An app for plain text shows a script too. One for programs is a terminal.
        if workspace.urlsForApplications(toOpen: .plainText).contains(app) { return false }
        return isOne([.executable, .script]) || workspace.urlsForApplications(toOpen: .unixExecutable).contains(app)
    }
}
