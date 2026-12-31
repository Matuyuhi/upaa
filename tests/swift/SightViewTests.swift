import AppKit
import XCTest
@testable import UpaaKit

/// The views in sight of a list shown in place of another.
@MainActor
final class SightViewTests: XCTestCase {
    private var window: NSWindow!
    private var scroll: NSScrollView!
    private var sight: SightView!
    private var isVoiceOverOn = false
    private var made = ""

    override func setUp() async throws {
        sight = SightView(isVoiceOverOn: { [unowned self] in self.isVoiceOverOn })
        let stack = NSStackView()
        scroll = Chrome.scroller(stack)
        stack.edgeInsets = NSEdgeInsets()
        stack.addFullWidth(sight)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: .borderless,
                          backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = scroll
    }

    override func tearDown() async throws { window.close() }

    /// Shows a row for each letter, and returns the ones that were made for it.
    private func show(_ letters: String, height: CGFloat) -> String {
        made = ""
        let all = Array(letters)
        sight.show(all, arrange: { width in
            SightView.column(all.map { _ in (top: 1, inset: 5, height: height) }, width: width)
        }, make: { [unowned self] index in
            self.made.append(all[index])
            return NSTextField(labelWithString: String(all[index]))
        })
        window.layoutIfNeeded()
        return String(made.sorted())
    }

    func testOnlyNewViewsAreMadeAndAllAreInOrder() {
        for (letters, new) in [
            ("", ""), ("abcd", "abcd"), ("abcd", ""),
            // At the start, in the middle and at the end.
            ("xabycdz", "xyz"),
            // Gone from the same places.
            ("abcd", ""),
            // The last goes first, as the links of a host with a new one, and two change places.
            ("dabc", ""), ("bacd", ""),
            ("cexa", "ex"), ("q", "q"), ("", ""), ("ab", "ab"),
        ] {
            XCTAssertEqual(show(letters, height: 10), new, letters)
            // The order VoiceOver reads them in.
            XCTAssertEqual(sight.words, letters.map(String.init), letters)
            XCTAssertEqual(sight.subviews.map(\.frame), sight.places, letters)
            XCTAssertEqual(sight.frame.height, CGFloat(letters.count) * 11, letters)
        }
    }

    func testVoiceOverReadsThemInOrderWhenItIsTurnedOnFurtherDown() {
        let letters = "abcdefghijklmnopqrstuvwxyz"
        // Two are in sight, and two more on each side.
        _ = show(letters, height: 49)
        XCTAssertEqual(sight.words, ["a", "b", "c", "d"])
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 500))
        window.layoutIfNeeded()
        XCTAssertEqual(sight.words, ["i", "j", "k", "l", "m", "n"])
        isVoiceOverOn = true
        sight.needsLayout = true
        window.layoutIfNeeded()
        XCTAssertEqual(sight.words, letters.map(String.init))
    }
}
