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
        let app = workspace.urlForApplication(toOpen: target)
        let id = app.flatMap { Bundle(url: $0)?.bundleIdentifier?.lowercased() }
        self.init(type, isTerminal: id.map(Self.terminals.contains) ?? false,
                  isTextEditor: app.map(workspace.urlsForApplications(toOpen: .plainText).contains) ?? false)
    }

    /// How a file of the type opens, whose default app is a terminal, or opens plain text. A terminal may say that it does
    /// too, but runs programs and scripts, and its own files, such as Terminal's settings, can name a program.
    init(_ type: UTType, isTerminal: Bool, isTextEditor: Bool) {
        let isOne = { (kinds: [UTType]) in kinds.contains { type.conforms(to: $0) } }
        let runs = isTerminal || isOne([.executable, .script]) && !isTextEditor
        self = runs || isOne([.internetLocation, .internetShortcut, .aliasFile]) ? .text : .app
    }

    /// The bundle identifiers, in lowercase, of the apps that say they are a shell for programs, as upaa does in its
    /// Info.plist. NSWorkspace does not tell the role an app has for a type.
    private static var terminals: Set<String> {
        let ids = LSCopyAllRoleHandlersForContentType(UTType.unixExecutable.identifier as CFString, .shell)?.takeRetainedValue()
        return Set((ids as? [String] ?? []).map { $0.lowercased() })
    }
}
