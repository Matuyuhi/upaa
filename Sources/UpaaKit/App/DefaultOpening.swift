import AppKit
import UniformTypeIdentifiers

/// How a file opens when no editor is chosen, so that what is in it shows: not in an app that would run it, or go where
/// it points.
enum DefaultOpening {
    /// In the Mac's default app for it, in the Mac's editor for plain text, or selected in Finder.
    case app, text, finder

    init(_ file: URL) {
        let workspace = NSWorkspace.shared
        let target = file.resolvingSymlinksInPath()
        guard !workspace.isFilePackage(atPath: target.path) else { self = .finder; return }
        guard let type = try? target.resourceValues(forKeys: [.contentTypeKey]).contentType else { self = .app; return }
        let isOne = { (kinds: [UTType]) in kinds.contains { type.conforms(to: $0) } }
        guard !isOne([.internetLocation, .internetShortcut, .aliasFile]) else { self = .text; return }
        guard let app = workspace.urlForApplication(toOpen: target) else { self = .app; return }
        // A terminal runs programs and scripts, though some say that they open any text too, and an editor shows them. A
        // terminal's own files, such as Terminal's settings, can name a program.
        let isTerminal = workspace.urlsForApplications(toOpen: .unixExecutable).contains(app)
        let showsText = workspace.urlsForApplications(toOpen: .plainText).contains(app)
        let runs = isOne([.executable, .script]) ? isTerminal || !showsText : isTerminal && !showsText
        self = runs ? .text : .app
    }
}
