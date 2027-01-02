import AppKit
import CUpaaCore

/// What a pane's last command printed, on its way to a Claude Code beside the pane (#702): the button on it while the pointer
/// is over it, the mark on the rows that would go, and the box that shows it first when it is not all in view.
final class PaneOutput {
    private unowned let pane: TerminalView
    /// What the Claude Code that would get it is doing, nil without one in the tab. While it waits for the user the button is
    /// off, since the text would go into the answer.
    var claude: ClaudeStatus? {
        didSet { if claude != oldValue { pane.showLink() } }
    }
    /// Whether it has the button and the mark (claude-output-button).
    var hasButton = true {
        didSet { if hasButton != oldValue { pane.showLink() } }
    }
    /// The button was pressed.
    var onAsk: (() -> Void)?

    private(set) lazy var button = OutputButton { [weak self] in self?.onAsk?() }
    let mark = Fill(PaneOutput.markColor)
    private(set) var box: OutputBox?
    /// The pane of the Claude Code that the box was opened from, which gets the keyboard back; nil for this one.
    private weak var asker: TerminalView?
    /// The output that went to a Claude Code. It stays marked until the next command, or a click on the pane.
    private var given: UInt64?
    /// The text of the output read last, by its id: the pointer moves over it many times.
    private var read: (id: UInt64, text: TextForClaude?)?

    /// Sizes from the design: the button's distance from the pane's right edge, and how far the mark goes past the rows' ends.
    private static let buttonInset: CGFloat = 10
    private static let markMargin: CGFloat = 4
    private static let markColor = NSColor(name: nil) {
        $0.isDark ? NSColor(rgb: 0x0a84ff, alpha: 0.34) : NSColor(rgb: 0x0a64d6, alpha: 0.17)
    }

    init(in pane: TerminalView) {
        self.pane = pane
        mark.isClickedThrough = true
    }

    /// The output that can go now, nil while a command runs and after one that printed nothing.
    var last: (output: UpaaOutput, text: TextForClaude)? {
        guard let output = pane.session.output else { return nil }
        if read?.id != output.id {
            read = (output.id, TextForClaude(output: pane.session.text(of: output), of: pane.session.command(of: output),
                                             code: Int(output.code), lostStart: output.cut))
        }
        return read?.text.map { (output, $0) }
    }

    /// What the command that runs has printed so far (#809), nil without one. Read each time, as there is more by then.
    var soFar: (output: UpaaOutput, text: TextForClaude)? {
        guard let output = pane.session.outputSoFar else { return nil }
        return TextForClaude(output: pane.session.text(of: output), of: pane.session.command(of: output), code: nil,
                             lostStart: output.cut).map { (output, $0) }
    }

    /// Whether the user can see all of it, so that no box needs to show it first.
    func isInView(_ output: UpaaOutput) -> Bool {
        output.top >= 0 && Int(output.top) + Int(output.rows) <= pane.gridSize.rows
    }

    /// Where a menu of this size opens: under the button, or in the middle of the pane while that does not show.
    func place(forMenuOf size: NSSize) -> NSPoint {
        guard button.superview != nil, !button.isHidden else {
            return NSPoint(x: (pane.bounds.width - size.width) / 2, y: (height + size.height) / 2)
        }
        return NSPoint(x: button.frame.maxX - size.width, y: button.frame.minY)
    }

    /// The pointer is at a place in the pane, on this view, or nowhere over it; or the rows moved under it. On what floats over
    /// the pane (the find bar) it is not on the output. This comes with everything that is printed, so it only asks for the
    /// output while something of it could show.
    func follow(_ place: NSPoint?, on view: NSView?) {
        let pointer = view === pane || view?.isDescendant(of: button) == true ? place : nil
        if let box, box.id.map({ $0 != pane.session.output?.id }) == true || !fits(box) { closeBox() }
        let shows = hasButton && claude != nil && (pointer != nil || given != nil || box != nil)
        let last = shows ? self.last : nil
        if given != last?.output.id { given = nil }
        guard let last, let rows = self.place(of: last.output) else {
            for view in [button, mark] as [NSView] where view.superview != nil { view.isHidden = true }
            return
        }

        button.show(last.text.size, isWaiting: claude == .asking)
        // In the middle of the first row in view.
        let rowHeight = pane.frame(ofRows: 0, count: 1).height
        let y = min(rows.maxY - (rowHeight + button.frame.height) / 2, height - button.frame.height)
        button.setFrameOrigin(NSPoint(x: pane.bounds.width - Self.buttonInset - button.frame.width, y: y))
        let isOverRows = pointer.map { rows.minY <= $0.y && $0.y < rows.maxY } == true
        let isOverButton = pointer.map(button.frame.contains) == true
        let wasShown = button.superview != nil && !button.isHidden
        let hasPointer = isOverRows || (isOverButton && wasShown)
        put(button, shows: box == nil && hasPointer)
        mark.frame = rows
        put(mark, shows: isOverButton && !button.isHidden || given == last.output.id || box?.id == last.output.id)
    }

    /// It went to a Claude Code.
    func give(_ id: UInt64) {
        given = id
        pane.showLink()
    }

    /// Takes the mark off, as a click takes a selection off.
    func unmark() {
        guard given != nil else { return }
        given = nil
        pane.showLink()
    }

    /// The output's rows that are in view, a little wider than the text; nil with none.
    private func place(of output: UpaaOutput) -> NSRect? {
        let place = pane.frame(ofRows: Int(output.top), count: Int(output.rows)).insetBy(dx: -Self.markMargin, dy: 0)
            .intersection(NSRect(x: 0, y: 0, width: pane.bounds.width, height: height))
        return place.isEmpty ? nil : place
    }

    /// The pane's height below what floats over its top.
    private var height: CGFloat { pane.bounds.height - pane.topInset }

    /// The button goes over the mark, and both under what floats over the pane: the find bar, the scroll bar and the boxes.
    private func put(_ view: NSView, shows: Bool) {
        if shows, view.superview == nil {
            let isOverMark = view === button && mark.superview != nil
            pane.addSubview(view, positioned: isOverMark ? .above : .below, relativeTo: isOverMark ? mark : nil)
        }
        view.isHidden = !shows
    }

    // MARK: The box

    /// Shows the text in a box over the pane, with the keyboard in it, and calls onGive when the user lets it go. id is the
    /// output's, nil for a selection and for what a running command has printed so far. The asker, or
    /// else this pane, gets the keyboard back.
    func show(_ text: TextForClaude, id: UInt64?, returningTo asker: TerminalView?, onGive: @escaping () -> Void) {
        closeBox()
        self.asker = asker
        let box = OutputBox(text, id: id, in: NSSize(width: pane.bounds.width, height: height)) { [weak self] gives in
            self?.closeBox()
            if gives { onGive() }
        }
        // The pane is then the one that Cmd-W closes and the header names.
        box.onFocus = { [weak pane = self.pane] in pane?.onFocus?() }
        box.add(over: pane)
        box.topAnchor.constraint(equalTo: pane.contentTop, constant: PaneBox.margin).isActive = true
        self.box = box
        pane.layoutSubtreeIfNeeded()
        box.come()
        pane.window?.makeFirstResponder(box)
        pane.showLink()
    }

    private func closeBox() {
        guard let box else { return }
        self.box = nil
        let hadKeyboard = box.hasKeyboard
        box.leave()
        if hadKeyboard {
            // Not to one that has closed, or that this pane, zoomed, is over.
            let isGone = asker.map { $0.window == nil || $0.isHiddenOrHasHiddenAncestor } != false
            pane.window?.makeFirstResponder(isGone ? pane : asker)
        }
        pane.showLink()
    }

    /// The box keeps the size it was made with, and goes when the pane gets narrower than that or too low for it. One that was
    /// too low from the start keeps it until it gets lower.
    private func fits(_ box: OutputBox) -> Bool {
        box.width <= pane.bounds.width && (box.frame.height + PaneBox.margin <= height || box.room.height <= height)
    }
}
