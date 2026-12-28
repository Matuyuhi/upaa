import AppKit
import XCTest
@testable import UpaaKit

/// What a drop on a pane types there (#237, #735). The question before a text that could run a command is in
/// tests/screens/drop-text.sh.
@MainActor
final class TerminalViewDropTests: XCTestCase {
    /// A drag over a pane, with only the pasteboard filled in.
    private final class Drag: NSObject, NSDraggingInfo {
        let draggingPasteboard = NSPasteboard.withUniqueName()
        let draggingDestinationWindow: NSWindow? = nil
        let draggingSourceOperationMask: NSDragOperation = [.copy, .link, .generic]
        let draggingLocation = NSPoint.zero
        let draggedImageLocation = NSPoint.zero
        let draggedImage: NSImage? = nil
        let draggingSource: Any? = nil
        let draggingSequenceNumber = 1
        var draggingFormation = NSDraggingFormation.default
        var animatesToDestination = false
        var numberOfValidItemsForDrop = 1
        let springLoadingHighlight = NSSpringLoadingHighlight.none

        init(_ items: [NSPasteboardWriting]) {
            super.init()
            draggingPasteboard.clearContents()
            draggingPasteboard.writeObjects(items)
        }

        deinit { draggingPasteboard.releaseGlobally() }

        func slideDraggedImage(to screenPoint: NSPoint) {}
        func resetSpringLoading() {}
        func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                    searchOptions: [NSPasteboard.ReadingOptionKey: Any],
                                    using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    }

    /// Drops the items on the pane as AppKit does, which only offers a drag of a type that the pane registered. Returns whether
    /// the pane took it.
    private func drop(_ items: [NSPasteboardWriting], on pane: TerminalView) -> Bool {
        let drag = Drag(items)
        return drag.draggingPasteboard.availableType(from: pane.registeredDraggedTypes) != nil
            && pane.draggingEntered(drag) == .copy && pane.performDragOperation(drag)
    }

    private func item(_ contents: [NSPasteboard.PasteboardType: String]) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for (type, text) in contents { item.setString(text, forType: type) }
        return item
    }

    /// Both panes echo what they get and show a Return as ^M.
    private func panes() throws -> WindowOfNumberedPanes {
        let window = try WindowOfNumberedPanes(script: "stty -icanon -isig -icrnl; printf 'ready>'; read _")
        window.tabs.splitRight(nil)
        return window
    }

    func testADropIsTypedIntoThePaneItIsDroppedOnWithoutAReturn() throws {
        let file = URL(fileURLWithPath: "/tmp/two words.png")
        let drops: [(items: [NSPasteboardWriting], typed: String)] = [
            (["error: two words" as NSString], "error: two words"),
            // A text that is an address stays as it was selected.
            (["https://example.com/a b" as NSString], "https://example.com/a b"),
            // A link has its address and what it is called.
            ([item([.URL: "https://example.com/?a=1&b=2", .string: "Example"])], "https://example.com/?a=1&b=2"),
            ([item([.URL: "https://example.com/1"]), item([.URL: "https://example.com/2"])], "https://example.com/1 https://example.com/2"),
            // A file, with its name as the text, as Finder gives it.
            ([item([.fileURL: file.absoluteString, .string: "two words.png"]), URL(fileURLWithPath: "/tmp/b") as NSURL], "/tmp/two\\ words.png /tmp/b"),
        ]
        for (items, typed) in drops {
            let window = try panes()
            // The other pane has the keyboard.
            XCTAssertEqual(window.order, "1+2*")
            XCTAssertTrue(drop(items, on: window[1]), typed)
            wait(for: "text of the drop") { window[1].session.plainText().contains(typed) }
            // Typed after it, with nothing between.
            window[1].session.write("|")
            XCTAssertTrue(window[1].session.waitForText("ready>" + typed + "|"), window[1].session.plainText())
            XCTAssertFalse(window[2].session.plainText().contains(typed))
        }
    }

    func testADropWithNothingToTypeIsRefused() throws {
        let image = NSImage(size: NSSize(width: 1, height: 1), flipped: false) { $0.fill(); return true }
        let window = try panes()
        // Safari's drag of an image that is written in the page has all of it as its address and as its text.
        let written = "data:image/png;base64,iVBORw0KGgo="
        for items: [NSPasteboardWriting] in [[], [item([.string: ""])], [image], [item([.URL: written, .string: written])]] {
            XCTAssertFalse(drop(items, on: window[1]))
        }
    }
}
