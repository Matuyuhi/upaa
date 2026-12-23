import XCTest
@testable import UpaaKit

/// Settings at the sizes a drag of its edges can give it.
@MainActor
final class SettingsWindowTests: XCTestCase {
    private func views<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
        view.isHidden ? [] : ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    /// The frame is kept in the defaults as the system writes it: the window's place and size, then its screen's.
    func testItOpensAtTheSizeItWasGivenLastWithinTheScreen() throws {
        // In the defaults of the test runner, not upaa's.
        let key = "NSWindow Frame \(SettingsWindow.frameName)"
        let before = UserDefaults.standard.string(forKey: key)
        defer { UserDefaults.standard.set(before, forKey: key) }
        func kept() throws -> [Substring] {
            Array(try XCTUnwrap(UserDefaults.standard.string(forKey: key)).split(separator: " ")[2..<4])
        }
        let screen = try XCTUnwrap(NSScreen.main)
        for (given, opened) in [(NSSize(width: 800, height: 600), NSSize(width: 800, height: 600)),
                                (NSSize(width: 9000, height: 9000), screen.visibleFrame.size)] {
            let numbers = [0, 0, given.width, given.height, screen.frame.minX, screen.frame.minY, screen.frame.width, screen.frame.height]
            UserDefaults.standard.set(numbers.map { "\(Int($0)) " }.joined(), forKey: key)
            let settings = SettingsWindow(config: Config(), problems: []) { _, _, _ in }
            let window = try XCTUnwrap(settings.window)
            XCTAssertEqual(window.frame.size, opened)
            XCTAssertTrue(screen.visibleFrame.contains(window.frame), "\(window.frame) is off \(screen.visibleFrame)")
            XCTAssertEqual(try kept(), ["\(Int(given.width))", "\(Int(given.height))"], "opening it does not change what is kept")

            window.setContentSize(NSSize(width: 760, height: 500))
            XCTAssertEqual(try kept(), ["760", "500"])
        }
    }

    func testTheSwitchForLongCommandsWritesGhosttysValues() {
        var saved: [String] = []
        let settings = SettingsWindow(config: Config(), problems: []) { key, values, _ in saved.append("\(key) = \(values)") }
        let control = settings.commandFinishSwitch
        XCTAssertEqual(control.state, .off)
        for state in [NSControl.StateValue.on, .off] {
            control.state = state
            control.sendAction(control.action, to: control.target)
        }
        XCTAssertEqual(saved, [#"notify-on-command-finish = ["unfocused"]"#, #"notify-on-command-finish = ["never"]"#])
        settings.show(config: Config(text: "notify-on-command-finish = unfocused"), problems: [])
        XCTAssertEqual(control.state, .on)
    }

    func testTheWarningsBoxFollowsLightAndDarkMode() throws { // #517
        let settings = SettingsWindow(config: Config(), problems: []) { _, _, _ in }
        let box = try XCTUnwrap(settings.banners[.general]?.row as? Fill)
        for mode in [NSAppearance.Name.darkAqua, .aqua] {
            settings.window?.appearance = NSAppearance(named: mode)
            for color in [box.color, try XCTUnwrap(box.edge)] {
                XCTAssertEqual(box.shade(of: color), box.shade(of: Chrome.warning), mode.rawValue)
            }
        }
    }

    // Which scroll bars a Mac shows depends on its mouse and on System Settings.
    func testEveryPageFitsAtAnySizeWithScrollBarsOverIt() throws { try checkPages(bars: .overlay) }
    func testEveryPageFitsAtAnySizeWithScrollBarsBesideIt() throws { try checkPages(bars: .legacy) }

    /// Each page as wide as the window leaves it, with its texts whole, and its controls on it and apart from each other.
    private func checkPages(bars: NSScroller.Style) throws {
        let file = "font-family = Menlo\nfont-family = Monaco\nfont-family = Courier\nlink-trusted-domain = github.com\n"
        let problem = String(repeating: "a line that could not be read, ", count: 8)
        let settings = SettingsWindow(config: Config(text: file), problems: [("mascot", problem), ("font-size", problem)]) { _, _, _ in }
        let window = try XCTUnwrap(settings.window)
        XCTAssertTrue(window.styleMask.contains(.resizable))
        let content = try XCTUnwrap(window.contentView)
        let sidebar = try XCTUnwrap(views(NSTableView.self, in: content).first)
        let scroll = try XCTUnwrap(views(NSScrollView.self, in: content).first { $0.documentView !== sidebar })
        XCTAssertEqual(sidebar.numberOfRows, 5)

        let least = window.contentMinSize
        for size in [SettingsWindow.size, least, NSSize(width: 1000, height: 700), least] {
            for row in 0..<sidebar.numberOfRows {
                scroll.scrollerStyle = bars
                window.setContentSize(size)
                sidebar.selectRowIndexes([row], byExtendingSelection: false)
                window.layoutIfNeeded()
                let place = "page \(row) at \(size)"
                XCTAssertEqual(content.frame.size, size, place)
                let page = try XCTUnwrap(scroll.documentView)
                // A bar beside the page shows once the page is laid out, and AppKit fits the page to what is left when the
                // window next updates, which layoutIfNeeded does not wait for.
                let limit = Date(timeIntervalSinceNow: 1)
                while abs(page.frame.width - scroll.contentView.bounds.width) > 1, Date() < limit {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01))
                }
                XCTAssertEqual(page.frame.width, scroll.contentView.bounds.width, accuracy: 1, place)

                // A control's own parts, such as a stepper's arrows, are not looked at.
                let controls = views(NSControl.self, in: page).filter { $0.superview?.enclosingControl == nil }
                XCTAssertFalse(controls.isEmpty, place)
                let frames = controls.map { page.convert($0.alignmentRect(forFrame: $0.frame), from: $0.superview) }
                for (index, frame) in frames.enumerated() {
                    XCTAssertTrue(page.bounds.insetBy(dx: -1, dy: -1).contains(frame), "\(controls[index]) is off the \(place)")
                    for other in frames.indices.dropFirst(index + 1) where frame.insetBy(dx: 1, dy: 1).intersects(frames[other].insetBy(dx: 1, dy: 1)) {
                        XCTFail("\(controls[index]) is over \(controls[other]) on the \(place)")
                    }
                }
                for text in controls.compactMap({ $0 as? NSTextField }) {
                    let room = NSRect(x: 0, y: 0, width: text.bounds.width, height: .greatestFiniteMagnitude)
                    let needed = try XCTUnwrap(text.cell).cellSize(forBounds: room)
                    XCTAssertLessThanOrEqual(needed.height, text.bounds.height + 1, "“\(text.stringValue)” is cut on the \(place)")
                    XCTAssertLessThanOrEqual(needed.width, text.bounds.width + 1, "“\(text.stringValue)” is cut on the \(place)")
                }
            }
        }
    }
}

private extension NSView {
    /// The control this view is in, or is.
    var enclosingControl: NSControl? { (self as? NSControl) ?? superview?.enclosingControl }
}
