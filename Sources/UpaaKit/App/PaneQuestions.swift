import AppKit

/// What the ssh's that run in a pane ask (#540): the first one in a box over the pane, and the others after it. The
/// keyboard stays where it is until the user clicks the box's field, so what is typed into Claude Code never ends up there.
final class PaneQuestions {
    private struct Asked {
        let id = UUID()
        let question: SSHQuestion
        let asker: SSHAsker
        let answer: (String?) -> Void
    }

    private unowned let pane: TerminalView
    private var asked: [Asked] = []
    private(set) var box: QuestionBox?
    /// The last password question that got an answer. ssh asks the same once more when it was wrong.
    private var answered: (ssh: pid_t, title: String)?
    /// The box's place: under the pane's top, or over its bottom while the cursor is at the top (place).
    private var places: (top: NSLayoutConstraint, bottom: NSLayoutConstraint)?
    /// The question that shows changed.
    var onChange: (() -> Void)?
    /// The question that shows.
    var current: SSHQuestion? { asked.first?.question }

    /// The box's distance from the pane's edges, and the widest it gets.
    private static let inset: CGFloat = 10
    private static let maxWidth: CGFloat = 460
    /// How many rows around the cursor's stay free too: Claude Code's input has a line above and below it.
    private static let freeRows: CGFloat = 2

    init(in pane: TerminalView) {
        self.pane = pane
    }

    /// The pane closed.
    deinit {
        asked.forEach { $0.answer(nil) }
    }

    /// Asks the question, and calls answer once, with nil when the user cancels or it is taken back. Returns what takes it
    /// back.
    func ask(_ question: SSHQuestion, by asker: SSHAsker, answer: @escaping (String?) -> Void) -> () -> Void {
        let new = Asked(question: question, asker: asker, answer: answer)
        asked.append(new)
        if asked.count == 1 { show() }
        return { [weak self] in self?.end(new.id, with: nil) }
    }

    private func end(_ id: UUID, with answer: String?) {
        guard let index = asked.firstIndex(where: { $0.id == id }) else { return }
        let ended = asked.remove(at: index)
        if answer != nil, case .secret = ended.question.kind { answered = (ended.asker.pid, ended.question.title) }
        ended.answer(answer)
        if index == 0 { show() }
    }

    /// Shows the first question, or takes the box away when there is none.
    private func show() {
        if let box {
            let hadKeyboard = box.hasKeyboard
            box.leave()
            if hadKeyboard { pane.window?.makeFirstResponder(pane) }
        }
        box = nil
        places = nil
        defer { onChange?() }
        guard let first = asked.first else { return }
        let folder = pane.session.cwd.map(Chrome.place) ?? ""
        let again = answered.map { $0 == (first.asker.pid, first.question.title) } ?? false
        let box = QuestionBox(first.question, by: first.asker, in: folder, again: again) { [weak self] in self?.end(first.id, with: $0) }
        // The pane is then the one that Cmd-W closes and the header names.
        box.onFocus = { [weak pane = self.pane] in pane?.onFocus?() }
        box.translatesAutoresizingMaskIntoConstraints = false
        pane.addSubview(box)
        let width = box.widthAnchor.constraint(equalTo: pane.widthAnchor, constant: -2 * Self.inset)
        width.priority = .defaultHigh
        let places = (top: box.topAnchor.constraint(equalTo: pane.contentTop, constant: Self.inset),
                      bottom: box.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -Self.inset))
        NSLayoutConstraint.activate([
            width,
            box.widthAnchor.constraint(lessThanOrEqualToConstant: Self.maxWidth),
            box.centerXAnchor.constraint(equalTo: pane.centerXAnchor),
            places.top,
        ])
        self.box = box
        self.places = places
        pane.layoutSubtreeIfNeeded()
        place(animated: false)
        box.alphaValue = 0
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Chrome.animation
            box.animator().alphaValue = 1
        }
        if let window = pane.window {
            NSAccessibility.post(element: window, notification: .announcementRequested, userInfo: [
                .announcement: first.question.title, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
    }

    /// Moves the box off the rows around the cursor, where Claude Code's input is: at the top of a pane it has just started in.
    func place(animated: Bool = true) {
        guard let box, let places else { return }
        let atTop = places.top.isActive
        guard Self.isAtTop(now: atTop, height: box.frame.height, over: pane.cursorFrame, finding: pane.finding,
                           top: pane.bounds.height - pane.topInset) != atTop else { return }
        // The one in use goes first, as both at once would stretch the box.
        (atTop ? places.top : places.bottom).isActive = false
        (atTop ? places.bottom : places.top).isActive = true
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? Chrome.animation : 0
            context.allowsImplicitAnimation = animated
            pane.layoutSubtreeIfNeeded()
        }
    }

    /// Whether a box of this height goes under the pane's top or over its bottom, which is 0: where it leaves the rows
    /// around the cursor free, and where it is now when both do or neither, or with no cursor in view. Under the top while
    /// the find bar is open, which is over the bottom.
    static func isAtTop(now: Bool, height: CGFloat, over cursor: NSRect?, finding: Bool, top: CGFloat) -> Bool {
        if finding { return true }
        guard let cursor else { return now }
        let taken = cursor.insetBy(dx: 0, dy: -cursor.height * freeRows)
        let coversAtTop = taken.maxY > top - inset - height
        let coversAtBottom = taken.minY < inset + height
        return coversAtTop == coversAtBottom ? now : coversAtBottom
    }
}
