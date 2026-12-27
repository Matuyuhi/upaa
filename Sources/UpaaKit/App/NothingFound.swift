import AppKit

/// What a ListSheet that looks in conversations too shows in place of its rows when none has the words typed.
final class NothingFound: NSStackView {
    init() {
        super.init(frame: .zero)
        orientation = .vertical
        addArrangedSubview(Chrome.label(String(localized: "No Matches"), size: Chrome.largeText, weight: .semibold))
        addArrangedSubview(Chrome.label(String(localized: "Not in titles, folders or conversations."), size: Chrome.smallText,
                                        color: .secondaryLabelColor))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }
}
