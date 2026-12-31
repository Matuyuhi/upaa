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
    var wheelSteps = WheelSteps()
    /// Runs while a selection drag is past the top or bottom edge, scrolling one row per tick.
    var autoscrollTimer: Timer?
    var lastDrag: NSEvent?
    /// When the last press came that began a selection (extendsSelection).
    var selectionPress: TimeInterval = 0
    /// The click under way opened a link (Cmd-click), so its drag and release go nowhere.
    var openedLink = false
    /// The buttons held whose press the program was told of (reportButton).
    var reportedButtons: Set<UInt8> = []
    /// Cmd is held over a link, which is underlined, with the pointing hand over it (showLink).
    var overLink = false
    /// The pointer is over the pane itself, where showLink gives it its shape.
    var overPane = false
    var hiddenPointer = HiddenPointer()
    /// The view has the keyboard in the key window. The program is told of each change, if it asked to be
    /// (TerminalSession.reportFocus), and without the keyboard the cursor is a hollow box (#313).
    private var focused = false {
        didSet {
            guard focused != oldValue else { return }
            session.reportFocus(focused)
            renderer.focused = focused
            hiddenPointer.forget()
            redraw(wakingMascot: false)
            SecureInput.shared.lookSoon()
        }
    }
    /// The input source that was on before a password was asked for, while the pane takes only letters (SecureInput).
    var sourceBefore: TISInputSource?
    /// Sees Cmd pressed and released while the view is in a window, also when another pane has the keyboard, and what shows
    /// the pointer without moving it: a mouse button and scrolling.
    private var eventMonitor: Any?
    /// Fires when the mascot's picture changes, or the search has more scrollback to go through, since neither waits
    /// on the screen changing.
    private var redrawTimer: Timer?
    private lazy var firstFrames = FirstFrames { [weak self] in self?.redraw(wakingMascot: false) }
    /// A redraw is waiting to run after the current event.
    private var redrawQueued = false
    /// Something other than redrawTimer asked for the next frame, so the mascot goes on moving rather than resting.
    private var wakesMascot = false
    /// A grid resize is waiting to follow the drawable's size.
    private var resizeQueued = false
    /// The view's place in the scrollback, along the right edge (#315).
    let scroller = TerminalScroller()
    /// Keeps the scroller below the chrome that floats over the top of the pane (topInset).
    private var scrollerTop: NSLayoutConstraint?
    /// The find bar (Cmd-F), floating over the bottom of the pane. Made the first time it opens.
    var findBar: FindBar?
    var finding = false
    /// What an ssh that runs in the pane asks (#540).
    private(set) lazy var questions = PaneQuestions(in: self)
    /// What the last command printed, on its way to a Claude Code beside the pane (#702).
    private(set) lazy var output = PaneOutput(in: self)
    /// What VoiceOver gets of the pane (#700).
    private(set) lazy var paneText = PaneText(of: self)
    /// The text that VoiceOver was last told of, nil while it is off.
    var told: ScreenText?
    /// Where the pane's own part starts, below the chrome that floats over its top (topInset).
    var contentTop: NSLayoutYAxisAnchor { scroller.topAnchor }
    /// The shared font at a screen scale (RenderCache), for when the view moves to a screen of another scale.
    var cacheForScale: ((Double) -> RenderCache?)?
    /// Where the Claude Code in the pane works, nil without one.
    var programFolder: (() -> String?)?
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
    var scale: CGFloat { window?.backingScaleFactor ?? CGFloat(renderer.cache.scale) }

    /// Text being composed with IME, which Zig overlays from the cursor's cell on when drawing.
    var markedText = MarkedText()
    /// What IME does with the keys.
    var composition = Composition()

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
        registerForDraggedTypes(NSPasteboard.droppedTypes)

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
        if (12...14).contains(Self.variant), let metal = layer as? CAMetalLayer {
            let queue = commandQueue
            DispatchQueue.main.async { Self.shrink(metal, queue, 15 - Int(Self.variant)) }
        }
        eventMonitor.map(NSEvent.removeMonitor)
    }

    static let variant = getenv("UPAA_VARIANT").flatMap { Int32(String(cString: $0)) } ?? 0
    static func shrink(_ metal: CAMetalLayer, _ queue: MTLCommandQueue, _ count: Int) {
        let start = CACurrentMediaTime()
        metal.drawableSize = CGSize(width: 1, height: 1)
        for _ in 0..<count {
            guard let drawable = metal.nextDrawable(), let buffer = queue.makeCommandBuffer() else { continue }
            buffer.present(drawable)
            buffer.commit()
        }
        let line = String(format: "SHRINK %d %.1f ms\n", variant, (CACurrentMediaTime() - start) * 1000)
        _ = line.withCString { write(2, $0, strlen($0)) }
    }
    func letGo() {
        guard let metal = layer as? CAMetalLayer else { return }
        switch Self.variant {
        case 9: DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in Self.shrink(metal, commandQueue, 3) }
        case 10: Self.shrink(metal, commandQueue, 1)
        case 15:
            metal.presentsWithTransaction = true
            metal.drawableSize = CGSize(width: 1, height: 1)
            guard let drawable = metal.nextDrawable(), let buffer = commandQueue.makeCommandBuffer() else { return }
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
        case 16:
            // The same, in a transaction of its own just before the one that takes the view away.
            metal.presentsWithTransaction = true
            metal.drawableSize = CGSize(width: 1, height: 1)
            guard let drawable = metal.nextDrawable(), let buffer = commandQueue.makeCommandBuffer() else { return }
            buffer.commit()
            buffer.waitUntilScheduled()
            drawable.present()
            CATransaction.flush()
        default: break
        }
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
    func redraw(wakingMascot: Bool = true) {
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
        eventMonitor.map(NSEvent.removeMonitor)
        eventMonitor = nil
        guard let window else { return }
        followScreenScale()
        NotificationCenter.default.addObserver(
            self, selector: #selector(occlusionChanged), name: NSWindow.didChangeOcclusionStateNotification, object: window)
        for name in Self.keyChanges {
            NotificationCenter.default.addObserver(self, selector: #selector(windowKeyChanged), name: name, object: window)
        }
        eventMonitor = NSEvent.addLocalMonitorForEvents(matching: Self.shownBy.union(.flagsChanged)) { [weak self] event in
            if event.type == .flagsChanged { self?.showLink() } else { self?.hiddenPointer.forget() }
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
        renderer.draw(
            session: session, preedit: markedText, commandBuffer: commandBuffer, pass: pass,
            viewport: (Int(drawableSize.width), Int(drawableSize.height)))
        commandBuffer.present(drawable)
        firstFrames.follow(commandBuffer)
        commandBuffer.commit()
        questions.place()
        tellVoiceOver()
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

    /// What shows a hidden pointer where it is.
    private static let shownBy: NSEvent.EventTypeMask = [
        .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp, .scrollWheel,
    ]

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

    override func selectAll(_ sender: Any?) {
        session.selectAll()
        redraw()
    }

    /// Edit > Clear Screen (Cmd-K, #264).
    @objc func clearScreen(_ sender: Any?) {
        if !session.clear() { NSSound.beep() }
    }

    /// Clear Screen is off where it does nothing, as under a full-screen program (#274), Paste with nothing to paste,
    /// Paste Selection before any text was selected, and Copy and Use Selection for Find without a selection.
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if item.action == #selector(clearScreen(_:)) { return session.canClear }
        if item.action == #selector(paste(_:)) { return NSPasteboard.general.canPaste }
        if item.action == #selector(pasteSelection(_:)) { return Self.lastSelection != nil }
        if item.action == #selector(copy(_:)) || item.action == #selector(useSelectionForFind(_:)) { return session.hasSelection }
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
        if !event.modifierFlags.contains(.command), hiddenPointer.hide(at: NSEvent.mouseLocation) {
            NSCursor.setHiddenUntilMouseMoves(true)
        }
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
            composition.begin(CompositionKey(
                own: event.characters(byApplyingModifiers: event.modifierFlags),
                isLetter: Self.printable(event.characters ?? "") != nil, isRepeat: event.isARepeat,
                hasControl: event.modifierFlags.contains(.control), asked: ProcessInfo.processInfo.systemUptime,
                wasMarked: wasComposing))
            // Go through IME. Committed characters arrive in insertText; text being composed arrives in setMarkedText.
            interpretKeyEvents([event])
            switch composition.end(now: ProcessInfo.processInfo.systemUptime, isMarked: hasMarkedText()) {
            case .program(let typed): text = typed
            case .inputMethod(let entered):
                if let entered = Self.printable(entered) { session.write(entered) }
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

    /// Arrow keys, Return, and similar keys arrive here instead of insertText, unless IME takes them. keyDown sends them.
    override func doCommand(by selector: Selector) { composition.leave() }

    /// The drawable size of a layer that is out of the window, the smallest there is (viewDidMoveToWindow).
    private static let hiddenDrawableSize = CGSize(width: 1, height: 1)
    /// How long a change of size waits before the grid follows it (mtkView(_:drawableSizeWillChange:)).
    private static let resizeDelay: TimeInterval = 0.025
    /// How long a view that is not shown waits before it hears of the next output (draw(in:)).
    private static let hiddenWakeDelay: TimeInterval = 0.25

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
