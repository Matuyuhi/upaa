import AppKit
import XCTest
@testable import UpaaKit

/// What the screen shows of panes that have just opened. Their window is over the others for a few seconds, and does not
/// take the keyboard.
@MainActor
final class TerminalViewFirstFramesTests: XCTestCase {
    /// Enough panes that some would show it: macOS dropped the last of the first frames in about one pane in ten.
    private static let windows = 5, across = 4, down = 3
    private static let side: CGFloat = 150
    /// Fills the pane with each color that is typed, and writes it at the top.
    private static let script = """
        stty -echo; printf '\\033[?25lready'
        while read -r color; do printf '\\033[48;2;%sm\\033[2J\\033[H%s' "$color" "$color"; done
        """
    /// Red, green, blue and at last yellow, each some milliseconds after the one before, sooner than the screen shows a frame.
    private static let colors = ["255;0;0", "0;255;0", "0;0;255", "255;255;0"], gaps = 0.001...0.006

    func testTheScreenShowsTheLastOfANewPanesFirstFrames() throws { // #618
        continueAfterFailure = false
        _ = NSApplication.shared
        let cache = try RenderCache(ofBuiltApp: Config(text: ""))
        for _ in 0..<Self.windows {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: CGFloat(Self.across) * Self.side, height: CGFloat(Self.down) * Self.side),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.level = .floating
            let sessions = try (0..<Self.across * Self.down).map { _ in try TerminalSession(cols: 80, rows: 24, command: Self.script) }
            let panes = try sessions.enumerated().map { place, session in
                XCTAssertTrue(session.waitForText("ready"))
                let pane = TerminalView(session: session, renderer: try XCTUnwrap(Renderer(cache: cache)))
                pane.frame = NSRect(x: CGFloat(place % Self.across) * Self.side, y: CGFloat(place / Self.across) * Self.side,
                                    width: Self.side, height: Self.side)
                window.contentView?.addSubview(pane)
                return pane
            }
            defer { window.close() }
            window.orderFrontRegardless()
            wait(for: "window on the screen") {
                handleEvents()
                return window.occlusionState.contains(.visible)
            }
            for pane in panes {
                for color in Self.colors {
                    pane.session.write(color + "\r")
                    handleEvents(for: .random(in: Self.gaps))
                }
            }
            wait(for: "last color from the scripts") {
                handleEvents()
                return panes.allSatisfy { $0.session.plainText().contains(Self.colors.last!) }
            }
            // Taking pictures right away brought out most of the frames that macOS had dropped.
            handleEvents(for: 0.3)
            wait(for: "last frame of each pane on the screen", limit: 2) {
                handleEvents()
                return isYellow(panes, in: window)
            }
        }
    }

    /// Lets the panes draw and AppKit hear from macOS, in turns as short as those of an app in use.
    private func handleEvents(for seconds: TimeInterval = 0.005) {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end {
            let turn = Date(timeIntervalSinceNow: 0.002)
            if let event = NSApp.nextEvent(matching: .any, until: turn, inMode: .default, dequeue: true) { NSApp.sendEvent(event) }
        }
    }

    /// Whether the middle of each pane is yellow in what macOS shows of the window. A picture of a window of the test's own
    /// needs no permission to record the screen.
    private func isYellow(_ panes: [TerminalView], in window: NSWindow) -> Bool {
        guard let image = CGWindowListCreateImage(.null, .optionIncludingWindow, CGWindowID(window.windowNumber), .nominalResolution)
        else { return false }
        let picture = NSBitmapImageRep(cgImage: image)
        return panes.allSatisfy { pane in
            guard let color = picture.colorAt(x: Int(pane.frame.midX), y: picture.pixelsHigh - Int(pane.frame.midY)) else { return false }
            return color.redComponent > 0.5 && color.greenComponent > 0.5 && color.blueComponent < 0.5
        }
    }
}
