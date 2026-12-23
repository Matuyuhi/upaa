import AppKit
import CUpaaCore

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
