import AppKit

/// Where upaa's windows are, and their sizes: a terminal window's is kept for the next launch, and one kept with other
/// screens comes back onto the screens there are.
enum WindowFrame {
    /// The name of the frame that a launch opens its window at when the system brings back none.
    static let name = "upaa"

    /// A screen: all of it, and what the menu bar and the Dock leave.
    typealias Screen = (whole: NSRect, free: NSRect)

    /// Keeps where the window is and its size for the next launch, unless it is full screen, which fills its screen.
    /// The window closed or quit last wins.
    static func save(of window: NSWindow) {
        guard !window.styleMask.contains(.fullScreen) else { return }
        window.saveFrame(usingName: name)
    }

    /// A window that a frame saved with other screens would leave partly off the screen comes back onto the screen it
    /// is mostly on, or the main one, made smaller if it does not fit.
    static func keepOnScreen(_ window: NSWindow) {
        let frame = onScreen(window.frame)
        if frame != window.frame { window.setFrame(frame, display: false) }
    }

    /// The frame that keepOnScreen gives a window with this one.
    static func onScreen(_ frame: NSRect) -> NSRect {
        func screen(_ screen: NSScreen) -> Screen { (screen.frame, screen.visibleFrame) }
        return fitted(frame, to: NSScreen.screens.map(screen), main: NSScreen.main.map(screen))
    }

    /// The frame on the screen that it shares the most with, or the main one if it is on none.
    static func fitted(_ frame: NSRect, to screens: [Screen], main: Screen?) -> NSRect {
        func shared(_ screen: Screen) -> CGFloat {
            let part = screen.whole.intersection(frame)
            return part.width * part.height
        }
        let screen = screens.filter { shared($0) > 0 }.max { shared($0) < shared($1) } ?? main
        guard let free = screen?.free else { return frame }
        var frame = frame
        frame.size = NSSize(width: min(frame.width, free.width), height: min(frame.height, free.height))
        frame.origin = NSPoint(x: min(max(frame.minX, free.minX), free.maxX - frame.width),
                               y: min(max(frame.minY, free.minY), free.maxY - frame.height))
        return frame
    }
}
