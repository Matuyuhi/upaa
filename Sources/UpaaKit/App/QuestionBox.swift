import AppKit

/// The box over a pane with a question of ssh's (#540, design 1): what it is for and what runs the ssh, a field for a
/// password, and the buttons. Return in the field answers and Escape cancels.
final class QuestionBox: PaneBox, NSTextFieldDelegate {
    private let question: SSHQuestion
    /// nil for a question that takes no password.
    private(set) var field: NSSecureTextField?
    private let onAnswer: (String?) -> Void
    /// The field took the keyboard.
    var onFocus: (() -> Void)?

    /// Tells when it takes the keyboard, which its delegate hears of only once something is typed.
    private final class Field: NSSecureTextField {
        var onFocus: (() -> Void)?

        override func becomeFirstResponder() -> Bool {
            guard super.becomeFirstResponder() else { return false }
            onFocus?()
            return true
        }
    }

    /// place is the pane's folder. again is for a question that ssh asks once more, as the answer was wrong.
    init(_ question: SSHQuestion, by asker: SSHAsker, in place: String, again: Bool, onAnswer: @escaping (String?) -> Void) {
        self.question = question
        self.onAnswer = onAnswer
        super.init()
        let source = Chrome.label(place.isEmpty ? asker.words : String(localized: "\(asker.words) (tab in \(place))"),
                                  size: Chrome.smallText, color: .secondaryLabelColor)
        // The whole command, with the host it connects to.
        source.toolTip = asker.command
        let words = addHeading(question.title, symbol: "lock.fill", tint: Chrome.warning)
        words.addFullWidth(source)
        for line in question.lines {
            words.addFullWidth(Self.wrapping(line, .monospacedSystemFont(ofSize: Chrome.smallText, weight: .regular)))
        }
        if again {
            words.addFullWidth(Chrome.label(String(localized: "That was not accepted. Try again."), size: Chrome.smallText,
                                            color: Chrome.warning))
        }
        // ssh waits for the security key whatever the answer.
        let refusal = question.kind == .notice ? String(localized: "Hide") : String(localized: "Cancel")
        var buttons = [NSButton(title: refusal, target: self, action: #selector(cancel))]
        switch question.kind {
        case .secret(let placeholder):
            let field = Field()
            field.onFocus = { [weak self] in self?.onFocus?() }
            field.placeholderString = placeholder
            field.setAccessibilityLabel(question.title)
            field.bezelStyle = .roundedBezel
            field.controlSize = .large
            field.delegate = self
            self.field = field
            parts.addFullWidth(field)
            buttons.append(mainButton(String(localized: "Continue"), #selector(answer)))
        case .confirm(let title):
            buttons.append(mainButton(title, #selector(answer)))
        case .notice:
            break
        }
        addButtons(buttons)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    @objc private func answer() {
        let answer = field?.stringValue ?? SSHQuestion.yes
        field?.stringValue = ""
        onAnswer(answer)
    }

    @objc private func cancel() {
        field?.stringValue = ""
        onAnswer(nil)
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)): answer()
        case #selector(NSResponder.cancelOperation(_:)): cancel()
        default: return false
        }
        return true
    }
}
