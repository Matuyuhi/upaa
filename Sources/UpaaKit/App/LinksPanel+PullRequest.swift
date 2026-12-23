import AppKit

extension LinksPanel {
    /// The space between two parts of the line.
    private static let partGap = "  "

    /// The second line of a pull request's row: its number, how its CI and its reviews went, or that it is merged.
    static func standing(of pullRequest: PullRequest, _ state: PullRequestState) -> NSTextField {
        let quiet = NSColor.secondaryLabelColor
        var parts: [(text: String, color: NSColor)] = [("#\(pullRequest.number)", quiet)]
        switch state.stage {
        case .merged: parts.append((String(localized: "Merged"), Chrome.merged))
        case .closed: parts.append((String(localized: "Closed"), quiet))
        case .open: if state.isDraft { parts.append((String(localized: "Draft"), quiet)) }
        }
        switch state.checks {
        case .passed?: parts.append((String(localized: "CI passed"), Chrome.added))
        case .running(let done, let all)?: parts.append((String(localized: "CI running \(done)/\(all)"), Chrome.running))
        case .failed(let names, _)?:
            parts += [(String(localized: "CI failed"), Chrome.removed), (names.joined(separator: ", "), quiet)]
        case nil: break
        }
        switch state.review {
        case .waiting?: parts.append((String(localized: "Waiting for review"), quiet))
        case .approved?: parts.append((String(localized: "Approved"), quiet))
        case .changesRequested?: parts.append((String(localized: "Changes requested"), quiet))
        case nil: break
        }
        // One text, so that a line too long for the panel ends in an ellipsis instead of squeezing each part.
        let line = NSMutableAttributedString()
        for part in parts {
            if line.length > 0 { line.append(NSAttributedString(string: partGap)) }
            line.append(NSAttributedString(string: part.text, attributes: [.foregroundColor: part.color]))
        }
        let ending = NSMutableParagraphStyle()
        ending.lineBreakMode = .byTruncatingTail
        line.addAttributes([.font: NSFont.systemFont(ofSize: Chrome.smallText), .paragraphStyle: ending],
                           range: NSRange(location: 0, length: line.length))
        let label = Chrome.label("", size: Chrome.smallText)
        label.attributedStringValue = line
        return label
    }
}
