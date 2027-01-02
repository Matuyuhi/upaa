import AppKit
import CUpaaCore

/// The mouse: scrolling, selecting, the links under the pointer, and the events programs get.
extension TerminalView {
    override func scrollWheel(with event: NSEvent) {
        // Trackpads report points; mouse wheels report lines, each as far sideways as it is up and down.
        let cell = CGSize(width: CGFloat(renderer.cellSize.width) / scale, height: CGFloat(renderer.cellSize.height) / scale)
        let step = event.hasPreciseScrollingDeltas ? cell : CGSize(width: cell.width / cell.height, height: 1)
        let (columns, rows) = wheelSteps.turn(
            by: CGVector(dx: event.scrollingDeltaX, dy: event.scrollingDeltaY), step: step, sideways: session.wantsMouse)
        if columns != 0 {
            // Also with Shift, which has nothing to select here: macOS gives a mouse's wheel turned with Shift as one that
            // goes sideways. The program gets it without the Shift, which has done its part.
            var turn = pointer(UPAA_POINTER_PRESS, event, button: columns > 0 ? Button.wheelLeft : Button.wheelRight)
            turn.mods &= ~UInt8(UPAA_MOD_SHIFT)
            for _ in 0..<abs(columns) { session.reportMouse(turn) }
            return
        }
        guard rows != 0 else { return }
        if reportsMouse(event) {
            for _ in 0..<abs(rows) {
                session.reportMouse(pointer(UPAA_POINTER_PRESS, event, button: rows > 0 ? Button.wheelUp : Button.wheelDown))
            }
            return
        }
        session.wheel(rows: -rows)
        scroller.flashScrollers()
        redraw()
        showLink()
    }

    /// Programs that ask for the mouse get clicks, movement and the wheel, unless Shift is held to select text instead
    /// (but for the wheel sideways, see scrollWheel).
    /// Without an event, as the keys are held now.
    func reportsMouse(_ event: NSEvent? = nil) -> Bool {
        !(event?.modifierFlags ?? NSEvent.modifierFlags).contains(.shift) && session.wantsMouse
    }

    override func mouseDown(with event: NSEvent) {
        questions.terminalWasUsed()
        // Before a program that asks for the mouse, which cannot be told of Cmd and so would take it as a plain click.
        if event.modifierFlags.contains(.command),
           let link = session.link(at: pointer(UPAA_POINTER_PRESS, event), folders: { linkFolders }) {
            openedLink = true
            // Once, not again for the second press of a double click.
            if event.clickCount == 1, let window { LinkOpener.open(link, config: session.config ?? Config(), window: window) }
            return
        }
        if reportButton(UPAA_POINTER_PRESS, event, Button.left) { return }
        output.unmark()
        let press = pointer(UPAA_POINTER_PRESS, event)
        renderer.pokeMascot(x: press.x, y: press.y)
        if extendsSelection(event) {
            drag(UPAA_POINTER_EXTEND, event)
            return
        }
        selectionPress = event.timestamp
        _ = session.select(press)
        redraw()
    }

    /// Whether a press is a Shift-click that moves the nearer end of the selection to the pointer (#699). Not while the
    /// program has the mouse, where Shift starts a selection, nor for the next click of a double or triple click.
    private func extendsSelection(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.shift), !session.wantsMouse, session.hasSelection else { return false }
        return event.clickCount == 1 || event.timestamp - selectionPress > NSEvent.doubleClickInterval
    }

    override func mouseDragged(with event: NSEvent) {
        if openedLink { return }
        if reportButton(UPAA_POINTER_DRAG, event, Button.left) { return }
        drag(UPAA_POINTER_DRAG, event)
    }

    /// Selects to the pointer, and scrolls while it is past the top or bottom edge.
    private func drag(_ kind: Int, _ event: NSEvent) {
        lastDrag = event
        let wantsAutoscroll = session.select(pointer(kind, event))
        redraw()
        if wantsAutoscroll, autoscrollTimer == nil {
            autoscrollTimer = Timer.scheduledTimer(withTimeInterval: Self.autoscrollInterval, repeats: true) { [weak self] _ in
                guard let self, let drag = self.lastDrag else { return }
                if !self.session.select(self.pointer(UPAA_POINTER_AUTOSCROLL, drag)) { self.stopAutoscroll() }
                self.redraw()
            }
        } else if !wantsAutoscroll {
            stopAutoscroll()
        }
    }

    override func mouseUp(with event: NSEvent) {
        stopAutoscroll()
        if openedLink {
            openedLink = false
            return
        }
        if reportButton(UPAA_POINTER_RELEASE, event, Button.left) { return }
        _ = session.select(pointer(UPAA_POINTER_RELEASE, event))
        if let text = session.selectionText() { Self.lastSelection = text }
        redraw()
    }

    override func rightMouseDown(with event: NSEvent) {
        if reportButton(UPAA_POINTER_PRESS, event, Button.right) { return }
        super.rightMouseDown(with: event)
    }

    /// The menu of a right click or a Control-click (#267), for this pane: it takes the keyboard first. None for a program
    /// that asks for the mouse, which gets the click instead (AppKit asks for the menu before mouseDown on a Control-click).
    override func menu(for event: NSEvent) -> NSMenu? {
        if reportsMouse(event) { return nil }
        window?.makeFirstResponder(self)
        let menu = NSMenu()
        menu.addItem(withTitle: String(localized: "Copy"), action: #selector(copy(_:)), keyEquivalent: "")
        menu.addItem(withTitle: String(localized: "Paste"), action: #selector(paste(_:)), keyEquivalent: "")
        if session.config?.claude != false {
            let ask = menu.addItem(withTitle: String(localized: "Ask Claude About Last Output"),
                                   action: #selector(TabbedWindow.askClaudeAboutOutput(_:)), keyEquivalent: "")
            if let item = UpaaApp.commands[UpaaApp.askAboutOutput] {
                (ask.keyEquivalent, ask.keyEquivalentModifierMask) = (item.keyEquivalent, item.keyEquivalentModifierMask)
            }
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Split Right"), action: #selector(TabbedWindow.splitRight(_:)), keyEquivalent: "")
        menu.addItem(withTitle: String(localized: "Split Down"), action: #selector(TabbedWindow.splitDown(_:)), keyEquivalent: "")
        menu.addItem(withTitle: String(localized: "Fold Pane"), action: #selector(TabbedWindow.foldPane(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Clear Screen"), action: #selector(clearScreen(_:)), keyEquivalent: "")
        return menu
    }

    override func rightMouseDragged(with event: NSEvent) { reportButton(UPAA_POINTER_DRAG, event, Button.right) }
    override func rightMouseUp(with event: NSEvent) { reportButton(UPAA_POINTER_RELEASE, event, Button.right) }

    override func otherMouseDown(with event: NSEvent) { reportButton(UPAA_POINTER_PRESS, event, Button.others[event.buttonNumber]) }
    override func otherMouseDragged(with event: NSEvent) { reportButton(UPAA_POINTER_DRAG, event, Button.others[event.buttonNumber]) }
    override func otherMouseUp(with event: NSEvent) { reportButton(UPAA_POINTER_RELEASE, event, Button.others[event.buttonNumber]) }

    /// Tells the program of a button, and returns whether it did: of a press if the program gets the mouse then, and of its
    /// drags and release if it was told of the press, whatever becomes of Shift meanwhile (#635). Without a button, of one
    /// that programs have no code for, nothing.
    @discardableResult
    private func reportButton(_ kind: Int, _ event: NSEvent, _ button: UInt8?) -> Bool {
        guard let button else { return false }
        if kind == UPAA_POINTER_PRESS {
            // A release may have gone missing, as when a sheet opened meanwhile.
            reportedButtons.remove(button)
            if reportsMouse(event) { reportedButtons.insert(button) }
        }
        guard reportedButtons.contains(button) else { return false }
        if kind == UPAA_POINTER_RELEASE { reportedButtons.remove(button) }
        session.reportMouse(pointer(kind, event, button: button))
        return true
    }

    override func mouseMoved(with event: NSEvent) {
        // Also when it comes back to where it was hidden before the next key.
        hiddenPointer.forget()
        showLink()
        // Sent only to a program that asked for every movement, and once for each cell (Session.reportMouse).
        if reportsMouse(event), isOver(event.locationInWindow) { session.reportMouse(pointer(UPAA_POINTER_DRAG, event)) }
    }

    override func mouseExited(with event: NSEvent) {
        showLink()
    }

    /// While Cmd is held in the key window, underlines the link under the pointer and shows the pointing hand over it, as
    /// Cmd-click opens it. Not for Cmd held in another app, whose release does not come here.
    /// Elsewhere over the pane the pointer is an I-beam, for selecting text, or an arrow where the program takes the
    /// mouse (#316). Over what floats above the pane (the tab bar, the find bar) it is left to them, as an arrow.
    func showLink() {
        let key = window?.isKeyWindow == true
        let command = NSEvent.modifierFlags.contains(.command) && key
        let location = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }.flatMap { bounds.contains($0) ? $0 : nil }
        if command || overLink {
            let (link, changed) = session.underlineLink(at: (command ? location : nil).map {
                pointer(UPAA_POINTER_PRESS, at: $0, flags: .command, time: ProcessInfo.processInfo.systemUptime)
            }, folders: { linkFolders })
            if changed { redraw() }
            overLink = link != nil
        }
        let wasOver = overPane
        let hit = key ? location.flatMap { window?.contentView?.hitTest(convert($0, to: nil)) } : nil
        overPane = hit === self
        if overPane {
            (overLink ? NSCursor.pointingHand : reportsMouse() ? NSCursor.arrow : NSCursor.iBeam).set()
        } else if wasOver {
            NSCursor.arrow.set()
        }
        output.follow(location, on: hit)
    }

    /// The folders that a relative path in the pane may start from. Claude Code writes them from where it works, or from
    /// where it was started.
    private var linkFolders: [String] { [programFolder?(), session.cwd].compactMap { $0 } }

    /// Whether a place in the window is over the pane itself, not over what floats above it.
    private func isOver(_ place: NSPoint) -> Bool { window?.contentView?.hitTest(place) === self }

    private func stopAutoscroll() {
        autoscrollTimer?.invalidate()
        autoscrollTimer = nil
    }

    /// The event as a pointer in drawable pixels from the top-left. button is only used when reporting to the program.
    func pointer(_ kind: Int, _ event: NSEvent, button: UInt8 = 0) -> UpaaPointer {
        pointer(kind, at: convert(event.locationInWindow, from: nil), flags: event.modifierFlags, time: event.timestamp, button: button)
    }

    /// A pointer at a location in the view, as pointer(_:_:button:) makes one from an event.
    func pointer(_ kind: Int, at location: NSPoint, flags: NSEvent.ModifierFlags, time: TimeInterval,
                         button: UInt8 = 0) -> UpaaPointer {
        let cell = renderer.cellSize
        return UpaaPointer(
            kind: UInt8(kind),
            button: button,
            mods: Self.mods(flags),
            rectangle: flags.contains(.option),
            x: location.x * scale,
            y: (bounds.height - location.y) * scale,
            time_ns: UInt64(time * Double(NSEC_PER_SEC)),
            repeat_interval_ns: UInt64(NSEvent.doubleClickInterval * Double(NSEC_PER_SEC)),
            repeat_distance: Double(cell.width),
            cols: UInt32(gridSize.cols), rows: UInt32(gridSize.rows),
            cell_width: UInt32(cell.width), cell_height: UInt32(cell.height),
            padding_left: UInt32(renderer.padding.horizontal), padding_top: UInt32(renderer.padding.top),
            padding_right: UInt32(renderer.padding.horizontal), padding_bottom: UInt32(renderer.padding.bottom),
            screen_width: UInt32(drawableSize.width), screen_height: UInt32(drawableSize.height))
    }

    /// How often a selection dragged past the edge scrolls.
    private static let autoscrollInterval: TimeInterval = 0.05

    /// Mouse buttons as libghostty-vt numbers them (GhosttyMouseButton). A wheel step is a press of 4 to 7.
    private enum Button {
        static let left: UInt8 = 1, right: UInt8 = 2, middle: UInt8 = 3, wheelUp: UInt8 = 4, wheelDown: UInt8 = 5,
                   wheelLeft: UInt8 = 6, wheelRight: UInt8 = 7, back: UInt8 = 8, forward: UInt8 = 9
        /// By the numbers AppKit gives them (NSEvent.buttonNumber).
        static let others = [2: middle, 3: back, 4: forward]
    }
}
