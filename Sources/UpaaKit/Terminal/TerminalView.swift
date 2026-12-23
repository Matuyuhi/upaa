import AppKit
import Carbon.HIToolbox
import CUpaaCore
import MetalKit

/// A view that displays one terminal and receives key input. Redraws only when the screen changes.
final class TerminalView: MTKView, MTKViewDelegate, NSMenuItemValidation {
    let session: TerminalSession
    let renderer: Renderer
    private let commandQueue: MTLCommandQueue
    private(set) var gridSize: (cols: Int, rows: Int) = (0, 0)
    /// The cursor cell from the last frame. The IME candidate window is placed below it.
    private var cursor: (col: Int, row: Int)?
    private var wheelSteps = WheelSteps()
    /// Runs while a selection drag is past the top or bottom edge, scrolling one row per tick.
    private var autoscrollTimer: Timer?
    private var lastDrag: NSEvent?
    /// The click under way opened a link (Cmd-click), so its drag and release go nowhere.
    private var openedLink = false
    /// Cmd is held over a link, which is underlined, with the pointing hand over it (showLink).
    private var overLink = false
    /// The pointer is over the pane itself, where showLink gives it its shape.
    private var overPane = false
    /// The view has the keyboard in the key window. The program is told of each change, if it asked to be
    /// (TerminalSession.reportFocus), and without the keyboard the cursor is a hollow box (#313).
    private var focused = false {
        didSet {
            guard focused != oldValue else { return }
            session.reportFocus(focused)
            renderer.focused = focused
            redraw(wakingMascot: false)
            SecureInput.shared.lookSoon()
        }
    }
    /// The input source that was on before a password was asked for, while the pane takes only letters (SecureInput).
    var sourceBefore: TISInputSource?
    /// Sees Cmd pressed and released while the view is in a window, also when another pane has the keyboard.
    private var modifierMonitor: Any?
    /// Fires when the mascot's picture changes, or the search has more scrollback to go through, since neither waits
    /// on the screen changing.
    private var redrawTimer: Timer?
    /// A redraw is waiting to run after the current event.
    private var redrawQueued = false
    /// Something other than redrawTimer asked for the next frame, so the mascot goes on moving rather than resting.
    private var wakesMascot = false
    /// A grid resize is waiting to follow the drawable's size.
    private var resizeQueued = false
    /// The view's place in the scrollback, along the right edge (#315).
    private let scroller = TerminalScroller()
    /// Keeps the scroller below the chrome that floats over the top of the pane (topInset).
    private var scrollerTop: NSLayoutConstraint?
    /// The find bar (Cmd-F), floating over the bottom of the pane. Made the first time it opens.
    private var findBar: FindBar?
    private(set) var finding = false
    /// What an ssh that runs in the pane asks (#540).
    private(set) lazy var questions = PaneQuestions(in: self)
    /// Where the pane's own part starts, below the chrome that floats over its top (topInset).
    var contentTop: NSLayoutYAxisAnchor { scroller.topAnchor }
    /// The shared font at a screen scale (RenderCache), for when the view moves to a screen of another scale.
    var cacheForScale: ((Double) -> RenderCache?)?
    /// This view took the keyboard (a click on it, or the window choosing it).
    var onFocus: (() -> Void)?
    /// A key was pressed in this view.
    var onKey: (() -> Void)?
    /// The grid changed size.
    var onResize: (() -> Void)?
    /// The screen changed (the program wrote something), whether or not the view is in the window.
    var onOutput: (() -> Void)?

    /// Drawable pixels per view point (2 on Retina). Not from the sizes of the two: a pane squeezed to no width between
    /// others is drawn too (#466).
    private var scale: CGFloat { window?.backingScaleFactor ?? CGFloat(renderer.cache.scale) }

    /// Text being composed with IME. Passed to Zig when drawing and overlaid with an underline at the cursor position.
    private var markedText = NSMutableAttributedString()
    /// Collects characters committed from IME during keyDown processing. nil outside keyDown.
    private var insertedText: String?

    init(session: TerminalSession, renderer: Renderer) {
        self.session = session
        self.renderer = renderer
        commandQueue = renderer.device.makeCommandQueue()!
        super.init(frame: .zero, device: renderer.device)
        // A renderer starts with the keyboard, for a picture drawn without a view (Snapshot).
        renderer.focused = focused
        colorPixelFormat = Renderer.pixelFormat
        // Draw only when something changes, and right away (redraw) rather than at the next display update.
        isPaused = true
        enableSetNeedsDisplay = false
        delegate = self
        session.onWakeup = { [weak self] in
            self?.redraw()
            // A link may have moved under the pointer, or away from it, with the output.
            self?.showLink()
            self?.onOutput?()
            // A program that asks for a password writes its question.
            if self?.focused == true { SecureInput.shared.look() }
        }
        session.setColors(dark: effectiveAppearance.isDark)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                       owner: self))
        registerForDraggedTypes([.fileURL])

        scroller.onScroll = { [weak self] row in
            self?.session.scroll(toRow: row)
            self?.redraw()
            self?.showLink()
        }
        scroller.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroller)
        let top = scroller.topAnchor.constraint(equalTo: topAnchor)
        scrollerTop = top
        NSLayoutConstraint.activate([
            top,
            scroller.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroller.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroller.widthAnchor.constraint(equalToConstant: TerminalScroller.width),
        ])
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    deinit {
        modifierMonitor.map(NSEvent.removeMonitor)
    }

    // MARK: Drawing

    /// Points kept free above the text, for chrome that floats over the terminal. The background still fills them.
    var topInset: CGFloat = 0 {
        didSet {
            guard topInset != oldValue else { return }
            renderer.extraTop = topInset
            scrollerTop?.constant = topInset
            if drawableSize.width > 0 { mtkView(self, drawableSizeWillChange: drawableSize) }
        }
    }

    /// How many of the window's layout animations (the right panel opening or closing) are running. The grid keeps its
    /// size until the last ends and follows the last size once, rather than telling the program every size in between
    /// (#225).
    var gridHolds = 0 {
        didSet { if oldValue > 0, gridHolds == 0 { fitGrid() } }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // The drawable needs a frame at its new size even when the grid stays the same.
        redraw()
        // Dragging the sidebar or the window changes the size every frame. Each grid change tells the shell (SIGWINCH),
        // and a shell still drawing its prompt for the last width would leave it rewrapped at the new one (#59). So the
        // grid follows at most every resizeDelay, with the size of that moment, as in Ghostty.
        // (A main-queue block rather than a Timer, since it also runs while the drag tracks the mouse.)
        guard !resizeQueued else { return }
        resizeQueued = true
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.resizeDelay) { [weak self] in self?.resizeGrid() }
    }

    private func resizeGrid() {
        resizeQueued = false
        guard gridHolds == 0 else { return }
        let (cols, rows) = renderer.gridSize(for: (Int(drawableSize.width), Int(drawableSize.height)))
        guard (cols, rows) != gridSize else { return }
        gridSize = (cols, rows)
        session.resize(
            cols: UInt16(clamping: cols), rows: UInt16(clamping: rows),
            cellWidth: renderer.cellSize.width, cellHeight: renderer.cellSize.height)
        // The text moved to other cells (Cmd-= with Cmd held over a link).
        showLink()
        onResize?()
    }

    /// Takes the grid and draws a frame at once, rather than after resizeDelay, for a pane about to be shown with none.
    func fitGrid() {
        guard drawableSize.width > 0 else { return }
        resizeGrid()
        draw()
    }

    /// Fits the grid to the cells of a new font (RenderCache.setFont) or scale, and steps the window's size by them.
    func fontChanged() {
        window?.contentResizeIncrements = renderer.cache.cellPoints
        // The cells' pixel size changed even if the grid did not.
        gridSize = (0, 0)
        if drawableSize.width > 0 { mtkView(self, drawableSizeWillChange: drawableSize) }
    }

    /// Draws once the current event has been handled. Requests made while handling one event share a frame.
    /// Every request but redrawTimer's is something happening in the view, which wakes the mascot.
    private func redraw(wakingMascot: Bool = true) {
        wakesMascot = wakesMascot || wakingMascot
        guard !redrawQueued else { return }
        redrawQueued = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.redrawQueued = false
            self.draw()
        }
    }

    /// A tab that comes back into the window needs a frame, since it was not drawn while it was hidden.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // Taken out of the window (another tab chosen, with Cmd held for Cmd-1), it no longer shows a link.
        showLink()
        // Nor does it have the keyboard, whether or not the window took it from the view first.
        focused = hasKeyboard
        layer?.isOpaque = renderer.backgroundOpacity >= 1
        // The layer keeps three drawables of the view's size in pixels. Out of the window (a hidden tab) none is drawn,
        // so it gives up the two it does not show (#319); the one it shows stays until the frame drawn below.
        // The view's own drawableSize, which the grid is fitted to, stays as it was (MTKView does not document that);
        // where it followed the layer's instead, the layer takes its size back at once.
        if let metal = layer as? CAMetalLayer {
            if window == nil {
                let size = drawableSize
                metal.drawableSize = Self.hiddenDrawableSize
                if drawableSize != size { metal.drawableSize = size }
            } else if metal.drawableSize == Self.hiddenDrawableSize {
                metal.drawableSize = drawableSize
            }
        }
        NotificationCenter.default.removeObserver(self, name: NSWindow.didChangeOcclusionStateNotification, object: nil)
        for name in Self.keyChanges { NotificationCenter.default.removeObserver(self, name: name, object: nil) }
        modifierMonitor.map(NSEvent.removeMonitor)
        modifierMonitor = nil
        guard let window else { return }
        followScreenScale()
        NotificationCenter.default.addObserver(
            self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        for name in Self.keyChanges {
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyChanged), name: name, object: window)
        }
        modifierMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.showLink()
            return event
        }
        redraw()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        followScreenScale()
    }

    /// The window is on a screen of another scale than the font was drawn at (a Retina screen and one that is not, or
    /// the window moving between them), so the glyphs are drawn at its scale, or they would come out larger or smaller
    /// than the font size.
    private func followScreenScale() {
        guard let scale = window.map({ Double($0.backingScaleFactor) }), scale != renderer.cache.scale,
              let cache = cacheForScale?(scale) else { return }
        renderer.use(cache)
        fontChanged()
    }

    /// Nothing is drawn while no part of the window shows (hidden, minimized, covered, on another Space), so a frame
    /// follows when it shows again.
    @objc private func occlusionChanged() {
        redraw(wakingMascot: false)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        session.setColors(dark: effectiveAppearance.isDark)
        redraw()
    }

    func draw(in view: MTKView) {
        if wakesMascot { renderer.wakeMascot() }
        wakesMascot = false
        guard window?.occlusionState.contains(.visible) == true else {
            // No frame waits for the display here, so asking for the next change at once would have each read of a
            // program's output wake the main thread (#344). The tab's mark of new output (onOutput) needs it only now
            // and then.
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.hiddenWakeDelay) { [session] in
                _ = session.takeDirty()
            }
            return
        }
        // Register to receive the next change notification before drawing.
        _ = session.takeDirty()
        guard let pass = currentRenderPassDescriptor,
              let drawable = currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer()
        else { return }
        cursor = renderer.draw(
            session: session, preedit: markedText.string, commandBuffer: commandBuffer, pass: pass,
            viewport: (Int(drawableSize.width), Int(drawableSize.height)))
        commandBuffer.present(drawable)
        commandBuffer.commit()
        questions.place()
        if finding { findBar?.show(count: session.findCount) }
        scroller.show(
            total: renderer.scroll.total, top: renderer.scroll.top, visible: renderer.scroll.visible,
            rowHeight: CGFloat(renderer.cellSize.height) / scale)

        redrawTimer?.invalidate()
        redrawTimer = renderer.redrawDelay.map { delay in
            Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
                self?.redraw(wakingMascot: false)
            }
        }
    }

    /// The mascot says words in a bubble beside it, if this pane draws it (#262).
    func say(_ words: String) {
        guard renderer.mascot else { return }
        renderer.say(words)
        redraw()
    }

    /// Turns the mascot on (with its greeting) or off.
    func setMascot(_ on: Bool) {
        guard on != renderer.mascot else { return }
        renderer.mascot = on
        redraw()
    }

    // MARK: Scrolling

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

    // MARK: Selection

    /// Programs that ask for the mouse get clicks and the wheel, unless Shift is held to select text instead (but for the
    /// wheel sideways, see scrollWheel).
    /// Without an event, as the keys are held now.
    private func reportsMouse(_ event: NSEvent? = nil) -> Bool {
        !(event?.modifierFlags ?? NSEvent.modifierFlags).contains(.shift) && session.wantsMouse
    }

    override func mouseDown(with event: NSEvent) {
        // Before a program that asks for the mouse, which cannot be told of Cmd and so would take it as a plain click.
        if event.modifierFlags.contains(.command), let address = session.address(at: pointer(UPAA_POINTER_PRESS, event)) {
            openedLink = true
            // Once, not again for the second press of a double click.
            if event.clickCount == 1 { LinkOpener.open(address, config: session.config ?? Config(), window: window) }
            return
        }
        if reportsMouse(event) { return session.reportMouse(pointer(UPAA_POINTER_PRESS, event, button: Button.left)) }
        let press = pointer(UPAA_POINTER_PRESS, event)
        renderer.pokeMascot(x: press.x, y: press.y)
        _ = session.select(press)
        redraw()
    }

    override func mouseDragged(with event: NSEvent) {
        if openedLink { return }
        if reportsMouse(event) { return session.reportMouse(pointer(UPAA_POINTER_DRAG, event, button: Button.left)) }
        lastDrag = event
        let wantsAutoscroll = session.select(pointer(UPAA_POINTER_DRAG, event))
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
        if reportsMouse(event) { return session.reportMouse(pointer(UPAA_POINTER_RELEASE, event, button: Button.left)) }
        _ = session.select(pointer(UPAA_POINTER_RELEASE, event))
        if let text = session.selectionText() { Self.lastSelection = text }
        redraw()
    }

    override func rightMouseDown(with event: NSEvent) {
        if reportsMouse(event) { return session.reportMouse(pointer(UPAA_POINTER_PRESS, event, button: Button.right)) }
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
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Split Right"), action: #selector(TabbedWindow.splitRight(_:)), keyEquivalent: "")
        menu.addItem(withTitle: String(localized: "Split Down"), action: #selector(TabbedWindow.splitDown(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: String(localized: "Clear Screen"), action: #selector(clearScreen(_:)), keyEquivalent: "")
        return menu
    }

    override func rightMouseUp(with event: NSEvent) {
        if reportsMouse(event) { session.reportMouse(pointer(UPAA_POINTER_RELEASE, event, button: Button.right)) }
    }

    override func otherMouseDown(with event: NSEvent) {
        if reportsMouse(event) { session.reportMouse(pointer(UPAA_POINTER_PRESS, event, button: Button.middle)) }
    }

    override func otherMouseUp(with event: NSEvent) {
        if reportsMouse(event) { session.reportMouse(pointer(UPAA_POINTER_RELEASE, event, button: Button.middle)) }
    }

    override func mouseMoved(with event: NSEvent) {
        showLink()
    }

    override func mouseExited(with event: NSEvent) {
        showLink()
    }

    /// The window becoming the key window and no longer being it.
    private static let keyChanges = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification]

    /// Cmd released in another app after Cmd-Tab reaches no window here, so the link is taken off when the window goes.
    /// The pane has the keyboard only in the key window.
    @objc private func windowKeyChanged() {
        showLink()
        focused = hasKeyboard
    }

    /// The view is the one typing goes to: the first responder of the key window.
    private var hasKeyboard: Bool { window?.isKeyWindow == true && window?.firstResponder === self }

    /// While Cmd is held in the key window, underlines the link under the pointer and shows the pointing hand over it, as
    /// Cmd-click opens it. Not for Cmd held in another app, whose release does not come here.
    /// Elsewhere over the pane the pointer is an I-beam, for selecting text, or an arrow where the program takes the
    /// mouse (#316). Over what floats above the pane (the tab bar, the find bar) it is left to them, as an arrow.
    private func showLink() {
        let key = window?.isKeyWindow == true
        let command = NSEvent.modifierFlags.contains(.command) && key
        let location = window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }.flatMap { bounds.contains($0) ? $0 : nil }
        if command || overLink {
            let (link, changed) = session.underlineLink(at: (command ? location : nil).map {
                pointer(UPAA_POINTER_PRESS, at: $0, flags: .command, time: ProcessInfo.processInfo.systemUptime)
            })
            if changed { redraw() }
            overLink = link != nil
        }
        let wasOver = overPane
        overPane = key && location.map { window?.contentView?.hitTest(convert($0, to: nil)) === self } == true
        if overPane {
            (overLink ? NSCursor.pointingHand : reportsMouse() ? NSCursor.arrow : NSCursor.iBeam).set()
        } else if wasOver {
            NSCursor.arrow.set()
        }
    }

    private func stopAutoscroll() {
        autoscrollTimer?.invalidate()
        autoscrollTimer = nil
    }

    /// The event as a pointer in drawable pixels from the top-left. button is only used when reporting to the program.
    private func pointer(_ kind: Int, _ event: NSEvent, button: UInt8 = 0) -> UpaaPointer {
        pointer(kind, at: convert(event.locationInWindow, from: nil), flags: event.modifierFlags, time: event.timestamp, button: button)
    }

    /// A pointer at a location in the view, as pointer(_:_:button:) makes one from an event.
    private func pointer(_ kind: Int, at location: NSPoint, flags: NSEvent.ModifierFlags, time: TimeInterval,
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

    @objc func copy(_ sender: Any?) {
        _ = writeSelection(to: .general, types: [.string])
    }

    @objc func paste(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return }
        pasteText(text)
    }

    /// The text last selected with the mouse in any pane, for Edit > Paste Selection. As Ghostty's copy-on-select does on
    /// macOS, selecting keeps it here and leaves the clipboard as it is.
    private static var lastSelection: String?

    /// Shift-Cmd-V, as in Ghostty: pastes the text last selected.
    @objc func pasteSelection(_ sender: Any?) {
        guard let text = Self.lastSelection, !text.isEmpty else { return }
        pasteText(text)
    }

    /// Pastes text into the shell, asking first when it could run a command by itself.
    private func pasteText(_ text: String) {
        if session.paste(text, allowUnsafe: false) == .rejected, confirmUnsafePaste(text) {
            _ = session.paste(text, allowUnsafe: true)
        }
    }

    /// Asks before pasting text that could run a command as soon as it is pasted, showing its lines.
    private func confirmUnsafePaste(_ text: String) -> Bool {
        let alert = NSAlert()
        alert.messageText = String(localized: "Paste text that may run commands?")
        alert.informativeText = String(localized: "The text contains a line break or a control sequence, so the shell may run it as soon as it is pasted.")
        alert.accessoryView = TypedLinesView(TypedLines(text))
        alert.addButton(withTitle: String(localized: "Paste"))
        alert.addButton(withTitle: String(localized: "Cancel"))
        return alert.runModal() == .alertFirstButtonReturn
    }

    override func selectAll(_ sender: Any?) {
        session.selectAll()
        redraw()
    }

    /// Edit > Clear Screen (Cmd-K, #264).
    @objc func clearScreen(_ sender: Any?) {
        if !session.clear() { NSSound.beep() }
    }

    /// Clear Screen is off where it does nothing, as under a full-screen program (#274), and Paste Selection before any
    /// text was selected.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(clearScreen(_:)) { return session.canClear }
        if item.action == #selector(pasteSelection(_:)) { return Self.lastSelection != nil }
        if item.action == #selector(useSelectionForFind(_:)) { return session.hasSelection }
        return true
    }

    // View > the scrolling items (#265): Cmd-Up and Cmd-Down by prompt, Cmd-Home and Cmd-End to the ends, and
    // Cmd-Page Up and Cmd-Page Down by a screen.

    @objc func scrollToPreviousPrompt(_ sender: Any?) {
        scrollView { session, _ in session.scroll(prompts: -1) }
    }

    @objc func scrollToNextPrompt(_ sender: Any?) {
        scrollView { session, _ in session.scroll(prompts: 1) }
    }

    override func scrollToBeginningOfDocument(_ sender: Any?) {
        scrollView { session, _ in session.scroll(toTop: true) }
    }

    override func scrollToEndOfDocument(_ sender: Any?) {
        scrollView { session, _ in session.scroll(toTop: false) }
    }

    override func scrollPageUp(_ sender: Any?) {
        scrollView { $0.scroll(rows: -$1) }
    }

    override func scrollPageDown(_ sender: Any?) {
        scrollView { $0.scroll(rows: $1) }
    }

    /// Moves the view with the session and the screen's rows, then draws it.
    private func scrollView(_ move: (TerminalSession, Int) -> Void) {
        move(session, gridSize.rows)
        scroller.flashScrollers()
        redraw()
        showLink()
    }

    // MARK: Dropping files

    /// Characters a shell reads as more than part of a word. Each gets a backslash in front in a dropped path, as in
    /// Ghostty, so that the path stays one argument.
    private static let shellSpecials = Set("\\ ()[]{}<>\"'`!#$&;|*?^~\t".unicodeScalars)

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedPaths(sender).isEmpty ? [] : .copy
    }

    /// Files dropped from Finder (or any app) go in as their paths, escaped and with a space between them, pasted like
    /// text so that a program in bracketed paste mode (such as Claude Code) sees one paste.
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let paths = droppedPaths(sender)
        guard !paths.isEmpty else { return false }
        pasteText(paths.map(Self.shellEscaped).joined(separator: " "))
        return true
    }

    private func droppedPaths(_ sender: NSDraggingInfo) -> [String] {
        let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        return (urls as? [URL] ?? []).map(\.path)
    }

    /// The path with a backslash before each of shellSpecials, also for a file opened with upaa (AppDelegate.run).
    static func shellEscaped(_ path: String) -> String {
        var escaped = String.UnicodeScalarView()
        // By scalar, not by Character, as the shell reads it.
        for scalar in path.unicodeScalars {
            if shellSpecials.contains(scalar) { escaped.append("\\") }
            escaped.append(scalar)
        }
        return String(escaped)
    }

    // MARK: Find

    /// Cmd-F. Opens the find bar with the text it had, or takes the keyboard back to it, the text selected so that
    /// typing replaces it.
    @objc func showFindBar(_ sender: Any?) {
        let bar = findBar ?? makeFindBar()
        if !finding {
            finding = true
            session.find(bar.field.stringValue)
            bar.isHidden = false
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Chrome.animation
                bar.animator().alphaValue = 1
            }
            redraw()
        }
        window?.makeFirstResponder(bar.field)
        bar.field.selectText(nil)
    }

    /// Cmd-E, Use Selection for Find (#352): searches for the selected text, as Ghostty's search_selection does. The
    /// text also goes to the find pasteboard, which Cmd-G in other Mac apps searches for.
    @objc func useSelectionForFind(_ sender: Any?) {
        guard let text = session.selectionText() else { return }
        let found = NSPasteboard(name: .find)
        found.clearContents()
        found.setString(text, forType: .string)
        (findBar ?? makeFindBar()).field.stringValue = text
        // showFindBar searches only as it opens the bar.
        if finding {
            session.find(text)
            redraw()
        }
        showFindBar(sender)
    }

    /// Cmd-G, and Return in the find bar: the next older match. Opens the find bar while it is closed.
    @objc func findNextMatch(_ sender: Any?) {
        moveMatch(back: false)
    }

    /// Shift-Cmd-G, and Shift-Return in the find bar: the next newer match.
    @objc func findPreviousMatch(_ sender: Any?) {
        moveMatch(back: true)
    }

    private func moveMatch(back: Bool) {
        guard finding else { return showFindBar(nil) }
        session.findNext(back: back)
        redraw()
    }

    /// Escape or the close button. The matches are no longer marked, and the keyboard goes back to the terminal.
    private func closeFindBar() {
        guard finding, let bar = findBar else { return }
        finding = false
        session.find("")
        window?.makeFirstResponder(self)
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Chrome.animation
            bar.animator().alphaValue = 0
        }) { [weak self] in
            if self?.finding == false { bar.isHidden = true }
        }
        redraw()
    }

    private func makeFindBar() -> FindBar {
        let bar = FindBar()
        bar.onChange = { [weak self] text in
            self?.session.find(text)
            self?.redraw()
        }
        bar.onMove = { [weak self] back in self?.moveMatch(back: back) }
        bar.onClose = { [weak self] in self?.closeFindBar() }
        bar.alphaValue = 0
        bar.translatesAutoresizingMaskIntoConstraints = false
        addSubview(bar)
        NSLayoutConstraint.activate([
            bar.centerXAnchor.constraint(equalTo: centerXAnchor),
            bar.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Self.findBarInset),
        ])
        findBar = bar
        return bar
    }

    // MARK: Look Up and Services (#352)

    /// Look Up, from a force click or a three-finger tap: the dictionary's panel for the selected text under the
    /// pointer (on one row), or else for the word there, laid over it. Not where the program takes the mouse, as selecting is not.
    override func quickLook(with event: NSEvent) {
        guard !reportsMouse(event), let found = session.lookUp(at: pointer(UPAA_POINTER_PRESS, event)) else {
            return super.quickLook(with: event)
        }
        let cache = renderer.cache
        let x = CGFloat(renderer.padding.horizontal + found.col * cache.cellSize.width) / scale
        let baseline = CGFloat(renderer.padding.top + found.row * cache.cellSize.height + cache.baseline) / scale
        showDefinition(for: NSAttributedString(string: found.text, attributes: [.font: cache.font]),
                       at: NSPoint(x: x, y: bounds.height - baseline))
    }

    /// The app menu's Services that take text get the selection, as in Terminal.app.
    override func validRequestor(forSendType sendType: NSPasteboard.PasteboardType?,
                                 returnType: NSPasteboard.PasteboardType?) -> Any? {
        if sendType == .string, returnType == nil, session.hasSelection { return self }
        return super.validRequestor(forSendType: sendType, returnType: returnType)
    }

    // MARK: Key input

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        // The window names the view its first responder only after this returns.
        focused = window?.isKeyWindow == true
        onFocus?()
        return true
    }

    override func resignFirstResponder() -> Bool {
        guard super.resignFirstResponder() else { return false }
        focused = false
        return true
    }

    override func keyDown(with event: NSEvent) {
        onKey?()
        // Typing hides the pointer until it moves, so it does not cover the text (#316). Shortcuts with Cmd do not.
        if !event.modifierFlags.contains(.command) { NSCursor.setHiddenUntilMouseMoves(true) }
        if !hasMarkedText(), let binding = Self.binding(for: event) {
            switch binding {
            case .text(let text): session.write(text)
            case .action(let action): _ = NSApp.sendAction(action, to: nil, from: self)
            }
            return
        }
        // Other keys that include ⌘ are left to menu shortcuts.
        if event.modifierFlags.contains(.command) {
            super.keyDown(with: event)
            return
        }

        let wasComposing = hasMarkedText()
        // Option as Alt (macos-option-as-alt): the key's text without Option, which the encoder puts after ESC, so
        // Option-B is ESC b rather than ∫. It skips the input method, so that neither it nor an accent (Option-E) takes
        // the key. Not while the input method composes, which has the key.
        let optionIsAlt = !wasComposing && session.config?.optionIsAlt(event.modifierFlags) == true
        let text: String
        if optionIsAlt {
            text = event.characters(byApplyingModifiers: event.modifierFlags.subtracting(.option)) ?? ""
        } else {
            insertedText = ""
            // Go through IME. Committed characters arrive in insertText; text being composed arrives in setMarkedText.
            interpretKeyEvents([event])
            text = insertedText ?? ""
            insertedText = nil

            if wasComposing || hasMarkedText() {
                // Keys during composition belong to IME. Only the committed characters are sent to the shell.
                if !text.isEmpty { session.write(text) }
                return
            }
        }

        session.key(
            code: event.keyCode,
            isRepeat: event.isARepeat,
            mods: Self.mods(event.modifierFlags),
            unshifted: event.characters(byApplyingModifiers: [])?.unicodeScalars.first?.value ?? 0,
            text: Self.printable(text),
            optionIsAlt: optionIsAlt)
    }

    /// What a key does instead of being encoded for the program.
    enum Binding {
        /// Typed into the program as is.
        case text(String)
        /// Sent up the responder chain, to the window.
        case action(Selector)
    }

    /// Keys as Ghostty binds them on macOS, which the shell's line editor reads as moving by word (⌥← ⌥→), to the start
    /// or end of the line (⌘← ⌘→) and deleting the line (⌘⌫) (#263); and ⌃Tab and ⌃⇧Tab for the next and previous
    /// tab, as in Terminal.app and Safari (#266). Not while an input method composes, which takes them.
    static func binding(for event: NSEvent) -> Binding? {
        guard let key = event.specialKey else { return nil }
        let mods = event.modifierFlags.intersection([.shift, .control, .option, .command])
        switch (key, mods) {
        case (.leftArrow, [.option]): return .text("\u{1B}b")
        case (.rightArrow, [.option]): return .text("\u{1B}f")
        case (.leftArrow, [.command]): return .text("\u{01}")
        case (.rightArrow, [.command]): return .text("\u{05}")
        case (.delete, [.command]): return .text("\u{15}")
        case (.tab, [.control]): return .action(#selector(TabbedWindow.showNextTab(_:)))
        case (.backTab, [.control, .shift]), (.tab, [.control, .shift]):
            return .action(#selector(TabbedWindow.showPreviousTab(_:)))
        default: return nil
        }
    }

    /// Arrow keys, Return, and similar keys arrive here instead of insertText. They are sent as keys, so nothing is done here.
    override func doCommand(by selector: Selector) {}

    /// The drawable size of a layer that is out of the window, the smallest there is (viewDidMoveToWindow).
    private static let hiddenDrawableSize = CGSize(width: 1, height: 1)
    /// How long a change of size waits before the grid follows it (mtkView(_:drawableSizeWillChange:)).
    private static let resizeDelay: TimeInterval = 0.025
    /// How long a view that is not shown waits before it hears of the next output (draw(in:)).
    private static let hiddenWakeDelay: TimeInterval = 0.25
    /// How often a selection dragged past the edge scrolls.
    private static let autoscrollInterval: TimeInterval = 0.05
    /// The find bar's distance from the pane's bottom.
    private static let findBarInset: CGFloat = 14
    /// Mouse buttons as libghostty-vt numbers them (GhosttyMouseButton). A wheel step is a press of 4 to 7.
    private enum Button {
        static let left: UInt8 = 1, right: UInt8 = 2, middle: UInt8 = 3, wheelUp: UInt8 = 4, wheelDown: UInt8 = 5,
                   wheelLeft: UInt8 = 6, wheelRight: UInt8 = 7
    }

    static func mods(_ flags: NSEvent.ModifierFlags) -> UInt8 {
        var mods = 0
        if flags.contains(.shift) { mods |= UPAA_MOD_SHIFT }
        if flags.contains(.control) { mods |= UPAA_MOD_CTRL }
        if flags.contains(.option) { mods |= UPAA_MOD_ALT }
        if flags.contains(.command) { mods |= UPAA_MOD_SUPER }
        return UInt8(mods)
    }

    /// Control characters (such as 0x03 for Ctrl+C) and private-use characters assigned to arrow keys are
    /// not sent as text. The encoder builds them from the key and modifier keys. U+F8FF after those is the Apple logo.
    static func printable(_ text: String) -> String? {
        guard let first = text.unicodeScalars.first else { return nil }
        if first.value < 0x20 || first.value == 0x7F { return nil }
        if (0xF700..<0xF8FF).contains(first.value) { return nil }
        return text
    }
}

// MARK: IME

extension TerminalView: NSTextInputClient {
    func insertText(_ string: Any, replacementRange: NSRange) {
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        // Plain typing also arrives here, so this draws only when a composition ends. An extra frame before the
        // shell echoes the character would push the echo to a later display refresh.
        unmarkText()
        if insertedText != nil {
            insertedText! += text
        } else {
            // Input that does not go through keyDown (such as the character viewer).
            session.write(text)
        }
    }

    func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        if let attributed = string as? NSAttributedString {
            markedText = NSMutableAttributedString(attributedString: attributed)
        } else {
            markedText = NSMutableAttributedString(string: string as? String ?? "")
        }
        redraw()
    }

    func unmarkText() {
        guard hasMarkedText() else { return }
        markedText = NSMutableAttributedString()
        redraw()
    }

    func hasMarkedText() -> Bool {
        markedText.length > 0
    }

    func markedRange() -> NSRange {
        hasMarkedText() ? NSRange(location: 0, length: markedText.length) : NSRange(location: NSNotFound, length: 0)
    }

    func selectedRange() -> NSRange {
        NSRange(location: NSNotFound, length: 0)
    }

    func attributedSubstring(forProposedRange range: NSRange, actualRange: NSRangePointer?) -> NSAttributedString? {
        nil
    }

    func validAttributesForMarkedText() -> [NSAttributedString.Key] {
        []
    }

    /// Screen rect of the cursor cell (where composition starts). The input method shows its candidate window below it.
    func firstRect(forCharacterRange range: NSRange, actualRange: NSRangePointer?) -> NSRect {
        guard let window, let cursor else { return .zero }
        return window.convertToScreen(convert(frame(of: cursor), to: nil))
    }

    /// The cursor's cell as of the last frame, also while the program hides the cursor.
    var cursorFrame: NSRect? { renderer.cursorCell.map(frame(of:)) }

    private func frame(of cursor: (col: Int, row: Int)) -> NSRect {
        // Renderer works in drawable pixels from the top-left; the view is in points from the bottom-left.
        let cell = renderer.cellSize
        let x = CGFloat(renderer.padding.horizontal + cursor.col * cell.width) / scale
        let top = CGFloat(renderer.padding.top + cursor.row * cell.height) / scale
        let height = CGFloat(cell.height) / scale
        return NSRect(x: x, y: bounds.height - top - height, width: CGFloat(cell.width) / scale, height: height)
    }

    func characterIndex(for point: NSPoint) -> Int {
        NSNotFound
    }
}

// MARK: Services

extension TerminalView: NSServicesMenuRequestor {
    /// The selected text, for a service and for Copy.
    func writeSelection(to pboard: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        guard types.contains(.string), let text = session.selectionText() else { return false }
        pboard.clearContents()
        return pboard.setString(text, forType: .string)
    }
}
