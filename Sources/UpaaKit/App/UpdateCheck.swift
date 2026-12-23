import AppKit
import CUpaaCore

/// Checks whether a newer version is published on GitHub Releases, and installs it when asked to.
///
/// Queries GitHub when started (at launch, or when the check is turned on) and every hour after that while upaa runs,
/// and each time About upaa opens.
/// Setting the environment variable UPAA_NO_UPDATE_CHECK makes this do nothing.
enum UpdateCheck {
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/Matuyuhi/upaa/releases/latest")!
    /// How long after a query the next one is made while upaa runs.
    private static let interval: TimeInterval = 60 * 60
    /// How long the query may take before it is given up until the next one.
    private static let timeout: TimeInterval = 5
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

    /// Repeats the query until stop.
    private static var timer: Timer?

    /// Whether the check may ask GitHub at all.
    static var enabled: Bool { ProcessInfo.processInfo.environment["UPAA_NO_UPDATE_CHECK"] == nil }

    /// Passes to notify, on the main thread, the tag of a newer version: the one the previous query found, then each
    /// newer one that a query finds, now and every interval until stop.
    static func start(notify: @escaping (String) -> Void) {
        guard enabled else { return }
        if let tag = UserDefaults.standard.string(forKey: latestTagKey), upaa_version_is_newer(tag) {
            notify(tag)
        }
        query(notify: notify)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in query(notify: notify) }
    }

    static func stop() {
        timer?.invalidate()
        timer = nil
    }

    private static func query(notify: @escaping (String) -> Void) {
        fetch { tag, known in
            // A query still out when stop was called tells nothing, since the check is off. A version that a previous
            // query already announced is not shown again, so Later keeps it away.
            guard let tag, timer != nil, tag != known, upaa_version_is_newer(tag) else { return }
            notify(tag)
        }
    }

    /// Asks GitHub for the latest release and keeps its tag, also while the timer is stopped (About upaa asks this way).
    /// done gets, on the main thread, that tag (nil when the query failed) and the tag kept before it.
    static func fetch(done: @escaping (_ tag: String?, _ known: String?) -> Void) {
        let defaults = UserDefaults.standard
        var request = URLRequest(url: latestReleaseURL, timeoutInterval: timeout)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                  let release = try? JSONDecoder().decode(Release.self, from: data)
            else { return DispatchQueue.main.async { done(nil, nil) } }
            let known = defaults.string(forKey: latestTagKey)
            defaults.set(release.tag_name, forKey: latestTagKey)
            DispatchQueue.main.async { done(release.tag_name, known) }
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
/// toolbar's button away until the next launch. Once the version is installed, only Restart is left (#593). Escape only
/// closes the notice (#579). The buttons are stacked to the text's width, as macOS's alerts are (#187). The type sizes
/// are the panels' (A3, 1).
final class UpdateNotice: NSViewController {
    private static let insets = NSEdgeInsets(top: 20, left: 20, bottom: 20, right: 20)
    private static let spacing: CGFloat = 8
    /// The space between the text and the buttons.
    private static let buttonsGap: CGFloat = 16
    /// The text's width, which the buttons take too. A longer message wraps whatever the language.
    private static let textWidth: CGFloat = 260
    /// What it tells of. It changes while the notice shows: the app menu starts the install too, and the restart after
    /// it can be kept back.
    var update: UpdateState {
        didSet { showUpdate() }
    }
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let installButton = NSButton(title: "", target: nil, action: #selector(AppDelegate.installUpdate(_:)))
    private let copyButton = NSButton()

    init(_ update: UpdateState) {
        self.update = update
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        titleLabel.font = .systemFont(ofSize: Chrome.largeText, weight: .semibold)
        detail.font = .systemFont(ofSize: Chrome.smallText)
        detail.textColor = .secondaryLabelColor
        let later = NSButton(title: String(localized: "Later"), target: nil, action: #selector(AppDelegate.hideUpdate(_:)))
        var views: [NSView] = [titleLabel, detail]
        var buttons = [later]
        showUpdate()
        if update.canInstall {
            installButton.keyEquivalent = "\r"
            buttons.insert(installButton, at: 0)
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
        let stack = EscapeStack(views: views)
        stack.onEscape = { [weak self] in self?.dismiss(nil) }
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.edgeInsets = Self.insets
        stack.setCustomSpacing(Self.buttonsGap, after: views[views.count - buttons.count - 1])
        for view in [titleLabel, detail] + buttons {
            view.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        }
        // Without a width of its own, the sheet came out as wide as the text, with no inset at the sides (seen on the
        // Mac); it is as wide as the text and both insets.
        stack.widthAnchor.constraint(equalToConstant: Self.textWidth + Self.insets.left + Self.insets.right).isActive = true
        view = stack
    }

    private func showUpdate() {
        guard let tag = update.tag else { return }
        let current = String(cString: upaa_version())
        installButton.isEnabled = !update.installing
        guard update.installing || !update.needsOnlyRestart else {
            let installed = String(tag.trimmingPrefix("v"))
            titleLabel.stringValue = String(localized: "Restart to use \(installed)")
            detail.stringValue = String(localized: "It is installed. \(current) is still running.")
            installButton.title = String(localized: "Restart")
            return
        }
        titleLabel.stringValue = String(localized: "\(tag) is available")
        detail.stringValue = update.canInstall
            ? String(localized: "You have \(current). Updating opens upaa again.")
            : String(localized: "You have \(current).")
        installButton.title = update.installing ? String(localized: "Updating…") : String(localized: "Update and Restart")
    }

    @objc private func copyCommand(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(UpdateCheck.command, forType: .string)
        copyButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: String(localized: "Copied"))
    }
}
