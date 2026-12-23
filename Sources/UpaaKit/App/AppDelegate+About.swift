import AppKit
import CUpaaCore

/// About upaa, with whether a newer version is out, or installed so that only the restart is left.
extension AppDelegate {
    /// About upaa, the system's panel with a line under the version that says whether a newer one is out. While the check
    /// is on, it asks GitHub each time it opens, and puts the answer in the panel while it is still open.
    @objc func showAbout(_ sender: Any?) {
        guard UpdateCheck.enabled, config.autoUpdate else {
            return NSApp.orderFrontStandardAboutPanel(options: [.version: Self.build])
        }
        showAbout(line: String(localized: "Checking for a new version…"), color: .secondaryLabelColor)
        // The panel, which the system makes key. upaa's own windows are not panels, so if one is still key, the answer
        // is not shown rather than opening About again after it was closed.
        let panel = NSApp.keyWindow as? NSPanel
        UpdateCheck.fetch { [weak self] tag, known in
            guard let self else { return }
            // As the toolbar's check does: a version already announced is not shown again, so Later keeps it away, and
            // nothing is shown once the check is turned off.
            if let tag, tag != known, upaa_version_is_newer(tag), config.autoUpdate { update.tag = tag }
            guard panel?.isVisible == true else { return }
            let answer = Self.aboutLine(latest: tag, update)
            showAbout(line: answer.text, color: answer.color)
        }
    }

    /// The line for GitHub's answer, nil when there was none. What is installed is known without it.
    static func aboutLine(latest tag: String?, _ update: UpdateState) -> (text: String, color: NSColor) {
        if let title = update.restartTitle { return (title, .systemOrange) }
        return switch tag {
        case let tag? where upaa_version_is_newer(tag): (String(localized: "\(tag) is available"), .systemOrange)
        case .some: (String(localized: "This is the latest version"), .systemGreen)
        case nil: (String(localized: "Could not check for a new version"), .secondaryLabelColor)
        }
    }

    private func showAbout(line: String, color: NSColor) {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        NSApp.orderFrontStandardAboutPanel(options: [.version: Self.build, .credits: NSAttributedString(string: line, attributes: [
            .font: NSFont.systemFont(ofSize: Chrome.smallText), .foregroundColor: color, .paragraphStyle: paragraph,
        ])])
    }

    /// The build in parentheses after the version, such as "20261204 · a1b2c3d": the date and short hash of the commit
    /// it was built from, which scripts/build-app.sh puts into Info.plist.
    private static let build = ["CFBundleVersion", "UpaaCommit"]
        .compactMap { Bundle.main.object(forInfoDictionaryKey: $0) as? String }.joined(separator: " · ")
}
