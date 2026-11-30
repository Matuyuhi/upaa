import AppKit
import CUpaaCore

/// Checks whether a newer version is published on GitHub Releases, and installs it when asked to.
///
/// Queries GitHub at most once a day. Otherwise the previous result is used.
/// Setting the environment variable UPAA_NO_UPDATE_CHECK makes this do nothing.
enum UpdateCheck {
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/Matuyuhi/upaa/releases/latest")!
    private static let interval: TimeInterval = 24 * 60 * 60
    /// How long the query may take before it is given up until the next launch.
    private static let timeout: TimeInterval = 5
    private static let lastCheckedKey = "updateCheck.lastChecked"
    private static let latestTagKey = "updateCheck.latestTag"

    /// How often the shell that opens upaa again looks whether this process has quit.
    private static let relaunchPoll: TimeInterval = 0.2
    /// The app's name, as install.sh names it.
    private static let appName = "upaa.app"

    /// The command that installs the latest release (scripts/upaa-launcher.sh).
    static let command = "upaa update"

    /// Whether this copy can install a release in its own place: one named as install.sh names it, and not the one that
    /// scripts/build-app.sh builds in a checkout, which a release would replace.
    static var canInstall: Bool {
        let app = Bundle.main.bundleURL
        let checkout = app.deletingLastPathComponent().deletingLastPathComponent()
        return app.lastPathComponent == appName
            && !FileManager.default.fileExists(atPath: checkout.appendingPathComponent("build.zig.zon").path)
    }

    /// If a newer version is available, passes its tag to notify. notify is called on the main thread.
    static func run(notify: @escaping (String) -> Void) {
        guard ProcessInfo.processInfo.environment["UPAA_NO_UPDATE_CHECK"] == nil else { return }
        let defaults = UserDefaults.standard

        if let tag = defaults.string(forKey: latestTagKey), upaa_version_is_newer(tag) {
            notify(tag)
        }

        let lastChecked = defaults.object(forKey: lastCheckedKey) as? Date ?? .distantPast
        guard Date().timeIntervalSince(lastChecked) >= interval else { return }

        var request = URLRequest(url: latestReleaseURL, timeoutInterval: timeout)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                  let release = try? JSONDecoder().decode(Release.self, from: data)
            else { return }
            defaults.set(Date(), forKey: lastCheckedKey)
            let known = defaults.string(forKey: latestTagKey)
            defaults.set(release.tag_name, forKey: latestTagKey)
            // Do not show again a version that the previous result already announced.
            guard release.tag_name != known, upaa_version_is_newer(release.tag_name) else { return }
            DispatchQueue.main.async { notify(release.tag_name) }
        }.resume()
    }

    /// Installs the release tag where this app is, with that release's own install.sh (`upaa update <tag>`,
    /// scripts/upaa-launcher.sh). done gets, on the main thread, nil once it is installed, or else why it was not: the
    /// installer's last line.
    static func install(_ tag: String, done: @escaping (String?) -> Void) {
        let process = Process()
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/upaa")
        process.arguments = ["update", tag]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        DispatchQueue.global().async {
            var failure: String?
            do {
                try process.run()
                let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    failure = text.split(separator: "\n").last.map(String.init)
                        ?? String(localized: "The installer stopped without saying why.")
                }
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async { done(failure) }
        }
    }

    /// Opens this app again once this process has quit, from a shell that outlives it.
    static func relaunch() {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = [
            "-c", "while kill -0 \"$1\" 2> /dev/null; do sleep \"$2\"; done; open \"$3\"", "sh",
            String(ProcessInfo.processInfo.processIdentifier), String(relaunchPoll), Bundle.main.bundlePath,
        ]
        try? shell.run()
    }

    private struct Release: Decodable {
        let tag_name: String
    }
}

/// The update notice, in a sheet under the title bar: which version is out and which one runs, then Update and Restart
/// (or, where this copy cannot install a release, the command with a button that copies it), and Later, which takes the
/// toolbar's button away until the next launch. The buttons are stacked to the text's width, as macOS's alerts are
/// (#187). The type sizes are the panels' (A3, 1).
final class UpdateNotice: NSViewController {
    private static let insets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
    private static let spacing: CGFloat = 8
    /// The space between the text and the buttons.
    private static let buttonsGap: CGFloat = 16
    /// The text's width, which the buttons take too. A longer message wraps whatever the language.
    private static let textWidth: CGFloat = 260
    private let tag: String
    private let copyButton = NSButton()

    init(tag: String) {
        self.tag = tag
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        let current = String(cString: upaa_version())
        let title = NSTextField(wrappingLabelWithString: String(localized: "\(tag) is available"))
        title.font = .systemFont(ofSize: Chrome.largeText, weight: .semibold)
        let detail = NSTextField(wrappingLabelWithString: UpdateCheck.canInstall
            ? String(localized: "You have \(current). Updating opens upaa again.")
            : String(localized: "You have \(current)."))
        detail.font = .systemFont(ofSize: Chrome.smallText)
        detail.textColor = .secondaryLabelColor
        let later = NSButton(title: String(localized: "Later"), target: nil, action: #selector(AppDelegate.hideUpdate(_:)))
        later.keyEquivalent = "\u{1b}"
        var views: [NSView] = [title, detail]
        var buttons = [later]
        if UpdateCheck.canInstall {
            let install = NSButton(title: String(localized: "Update and Restart"), target: nil,
                                   action: #selector(AppDelegate.installUpdate(_:)))
            install.keyEquivalent = "\r"
            // Opened again while the release is being installed, it shows that instead of a second Update and Restart.
            if (NSApp.delegate as? AppDelegate)?.installingUpdate == true {
                install.isEnabled = false
                install.title = String(localized: "Updating…")
            }
            buttons.insert(install, at: 0)
        } else {
            copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: String(localized: "Copy"))
            copyButton.toolTip = String(localized: "Copy")
            copyButton.isBordered = false
            copyButton.target = self
            copyButton.action = #selector(copyCommand(_:))
            views.append(NSStackView(views: [
                Chrome.label(UpdateCheck.command, size: Chrome.text, mono: true, color: .secondaryLabelColor), copyButton,
            ]))
        }
        views += buttons
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.edgeInsets = Self.insets
        stack.setCustomSpacing(Self.buttonsGap, after: views[views.count - buttons.count - 1])
        for view in [title, detail] + buttons {
            view.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        }
        // A stack keeps its insets across its axis only loosely, so the sheet took the text's width with none at the
        // sides. The sheet is as wide as the text and both insets.
        stack.widthAnchor.constraint(equalToConstant: Self.textWidth + Self.insets.left + Self.insets.right).isActive = true
        view = stack
    }

    @objc private func copyCommand(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(UpdateCheck.command, forType: .string)
        copyButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: String(localized: "Copied"))
    }
}
