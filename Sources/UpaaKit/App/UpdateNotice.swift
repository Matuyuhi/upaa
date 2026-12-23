import AppKit
import CUpaaCore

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
    /// The release is being installed, also when the app menu started it: the button says so.
    var installing: Bool {
        didSet { showInstalling() }
    }
    private let installButton = NSButton(title: "", target: nil, action: #selector(AppDelegate.installUpdate(_:)))
    private let copyButton = NSButton()

    init(tag: String, installing: Bool) {
        self.tag = tag
        self.installing = installing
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
        later.keyEquivalent = NSButton.escapeKey
        var views: [NSView] = [title, detail]
        var buttons = [later]
        if UpdateCheck.canInstall {
            installButton.keyEquivalent = "\r"
            showInstalling()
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
        let stack = NSStackView(views: views)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = Self.spacing
        stack.edgeInsets = Self.insets
        stack.setCustomSpacing(Self.buttonsGap, after: views[views.count - buttons.count - 1])
        for view in [title, detail] + buttons {
            view.widthAnchor.constraint(equalToConstant: Self.textWidth).isActive = true
        }
        // Without a width of its own, the sheet came out as wide as the text, with no inset at the sides (seen on the
        // Mac); it is as wide as the text and both insets.
        stack.widthAnchor.constraint(equalToConstant: Self.textWidth + Self.insets.left + Self.insets.right).isActive = true
        view = stack
    }

    private func showInstalling() {
        installButton.isEnabled = !installing
        installButton.title = installing ? String(localized: "Updating…") : String(localized: "Update and Restart")
    }

    @objc private func copyCommand(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(UpdateCheck.command, forType: .string)
        copyButton.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: String(localized: "Copied"))
    }
}
