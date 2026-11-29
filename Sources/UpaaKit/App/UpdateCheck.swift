import AppKit
import CUpaaCore

/// Checks whether a newer version is published on GitHub Releases. It only notifies; it does not update.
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

    /// The command that installs the latest release (scripts/upaa-launcher.sh).
    static let command = "upaa update"

    /// If a newer version is available, passes the notice to notify. notify is called on the main thread.
    static func run(notify: @escaping (String) -> Void) {
        guard ProcessInfo.processInfo.environment["UPAA_NO_UPDATE_CHECK"] == nil else { return }
        let defaults = UserDefaults.standard

        if let tag = defaults.string(forKey: latestTagKey), let message = message(for: tag) {
            notify(message)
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
            guard release.tag_name != known, let message = message(for: release.tag_name) else { return }
            DispatchQueue.main.async { notify(message) }
        }.resume()
    }

    private static func message(for tag: String) -> String? {
        guard upaa_version_is_newer(tag) else { return nil }
        return String(localized: "\(tag) is available (current \(String(cString: upaa_version())))")
    }

    private struct Release: Decodable {
        let tag_name: String
    }
}

/// The update notice, in a popover under the toolbar's update button: the message, the command with a button that
/// copies it, and Later, which takes the button away until the next launch. The type sizes are the panels' (A3, 1).
final class UpdatePopover: NSViewController {
    private static let insets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
    private static let spacing: CGFloat = 8
    /// The message's width. The popover is this wide inside its insets whatever the language, and a longer message
    /// wraps, instead of the popover taking the width the message measured on one line.
    private static let textWidth: CGFloat = 260
    private let message: String
    private let copyButton = NSButton()

    init(message: String) {
        self.message = message
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func loadView() {
        copyButton.image = NSImage(systemSymbolName: "doc.on.doc", accessibilityDescription: String(localized: "Copy"))
        copyButton.toolTip = String(localized: "Copy")
        copyButton.isBordered = false
        copyButton.target = self
        copyButton.action = #selector(copyCommand(_:))
        let command = NSStackView(views: [
            Chrome.label(UpdateCheck.command, size: Chrome.text, mono: true, color: .secondaryLabelColor), copyButton,
        ])
        let later = NSButton(title: String(localized: "Later"), target: nil, action: #selector(AppDelegate.hideUpdate(_:)))
        later.controlSize = .small
        let text = NSTextField(wrappingLabelWithString: message)
        text.font = .systemFont(ofSize: Chrome.largeText, weight: .semibold)
        text.preferredMaxLayoutWidth = Self.textWidth
        let stack = NSStackView(views: [text, command, later])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.edgeInsets = Self.insets
        text.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        view = stack
        preferredContentSize = stack.fittingSize
    }

    @objc private func copyCommand(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(UpdateCheck.command, forType: .string)
        copyButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: String(localized: "Copied"))
    }
}
