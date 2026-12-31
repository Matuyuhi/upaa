import AppKit

/// What the ssh's that run in a pane ask (#540): the first one in a box over the pane, and the others after it. The
/// keyboard stays where it is until the user clicks the box's field, so what is typed into Claude Code never ends up there.
/// What is typed in the box is for nothing else either: once a question goes by itself, the keys go nowhere until the user
/// clicks a pane.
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
    /// Whether that answer was given with the keyboard in the box, and the terminal was not used since. The keyboard then goes
    /// on in the box that asks once more.
    private var goesOnInBox = false
    /// The box's place: under the pane's top, or over its bottom while the cursor is at the top (place).
    private var places: (top: NSLayoutConstraint, bottom: NSLayoutConstraint)?
    /// The question that shows changed.
    var onChange: (() -> Void)?
    /// The question that shows.
    var current: SSHQuestion? { asked.first?.question }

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
        return { [weak self] in self?.end(new.id, with: nil, byItself: true) }
    }

    /// A key, a click or a paste went to the terminal.
    func terminalWasUsed() { goesOnInBox = false }

    private func end(_ id: UUID, with answer: String?, byItself: Bool = false) {
        guard let index = asked.firstIndex(where: { $0.id == id }) else { return }
        let ended = asked.remove(at: index)
        if answer != nil, case .secret = ended.question.kind {
            answered = (ended.asker.pid, ended.question.title)
            goesOnInBox = box?.hasKeyboard == true
        }
        ended.answer(answer)
        if index == 0 { show(afterOneThatWentByItself: byItself) }
    }

    /// Shows the first question, or takes the box away when there is none.
    private func show(afterOneThatWentByItself: Bool = false) {
        if let box {
            let hadKeyboard = box.hasKeyboard
            box.leave()
            // With nil the window itself has it, and a key types nothing.
            if hadKeyboard { pane.window?.makeFirstResponder(afterOneThatWentByItself ? nil : pane) }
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
        box.add(over: pane)
        let places = (top: box.topAnchor.constraint(equalTo: pane.contentTop, constant: PaneBox.margin),
                      bottom: box.bottomAnchor.constraint(equalTo: pane.bottomAnchor, constant: -PaneBox.margin))
        places.top.isActive = true
        self.box = box
        self.places = places
        pane.layoutSubtreeIfNeeded()
        place(animated: false)
        box.come()
        if again, goesOnInBox, pane.window?.firstResponder === pane { pane.window?.makeFirstResponder(box.field) }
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
        let coversAtTop = taken.maxY > top - PaneBox.margin - height
        let coversAtBottom = taken.minY < PaneBox.margin + height
        return coversAtTop == coversAtBottom ? now : coversAtBottom
    }
}
