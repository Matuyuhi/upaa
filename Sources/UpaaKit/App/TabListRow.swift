import AppKit

/// A tab's row, with a close button at its right while the pointer is on it, and a program's progress along its bottom.
final class TabListRow: NSTableCellView {
    let close = NSButton()
    let progress = ProgressLine()
    var onClose: (() -> Void)?
    private static let closeInset: CGFloat = 4

    init() {
        super.init(frame: .zero)
        close.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: String(localized: "Close"))?
            .withSymbolConfiguration(.init(pointSize: Chrome.closeSymbolSize, weight: .semibold))
        close.isBordered = false
        close.isHidden = true
        close.contentTintColor = .secondaryLabelColor
        close.toolTip = String(localized: "Close Tab")
        close.target = self
        close.action = #selector(closeTab)
        close.translatesAutoresizingMaskIntoConstraints = false
        addSubview(close)
        progress.translatesAutoresizingMaskIntoConstraints = false
        addSubview(progress)
        NSLayoutConstraint.activate([
            close.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.closeInset),
            close.centerYAnchor.constraint(equalTo: centerYAnchor),
            close.widthAnchor.constraint(equalToConstant: Chrome.closeSize),
            close.heightAnchor.constraint(equalToConstant: Chrome.closeSize),
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect],
                                       owner: self, userInfo: nil))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func mouseEntered(with event: NSEvent) { close.isHidden = false }

    override func mouseExited(with event: NSEvent) { close.isHidden = true }

    override func otherMouseUp(with event: NSEvent) { onClose?() }

    @objc private func closeTab() { onClose?() }
}
