import XCTest
@testable import UpaaKit

/// What Cmd-V sends for each kind of thing on the clipboard, and whether Paste is on (#648).
@MainActor
final class NSPasteboardPastedTextTests: XCTestCase {
    private func read<Value>(_ items: [NSPasteboardWriting], _ value: (NSPasteboard) -> Value) -> Value {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.writeObjects(items)
        return value(pasteboard)
    }

    private func pastedText(of items: [NSPasteboardWriting]) -> String? {
        read(items) { $0.pastedText }
    }

    private func item(_ contents: [NSPasteboard.PasteboardType: String]) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        for (type, text) in contents { item.setString(text, forType: type) }
        return item
    }

    private func image() -> NSImage {
        NSImage(size: NSSize(width: 1, height: 1), flipped: false) { $0.fill(); return true }
    }

    /// Finder gives a copied file's name as its text.
    func testCopiedFilesArePastedAsTheirPathsAndNotTheirNames() {
        let file = { self.item([.fileURL: URL(fileURLWithPath: "/tmp/two words.png").absoluteString, .string: "two words.png"]) }
        XCTAssertEqual(pastedText(of: [file()]), "/tmp/two\\ words.png")
        let two = { [file(), URL(fileURLWithPath: "/tmp/日本語") as NSURL] as [NSPasteboardWriting] }
        XCTAssertEqual(pastedText(of: two()), "/tmp/two\\ words.png /tmp/日本語")
        XCTAssertEqual(read(two()) { $0.pasted?.files }, ["/tmp/two\\ words.png", "/tmp/日本語"])
        // AppleScript gives no text beside the file.
        XCTAssertEqual(pastedText(of: [item([.fileURL: URL(fileURLWithPath: "/tmp/two words.png").absoluteString])]), "/tmp/two\\ words.png")
    }

    func testTextIsPastedAsItIsAlsoWithAnImageBesideIt() {
        for text in ["one\ntwo", "file:///tmp/plain", "https://example.com/a b"] {
            XCTAssertEqual(pastedText(of: [text as NSString]), text)
            XCTAssertEqual(read([text as NSString]) { $0.pasted?.files }, [])
            XCTAssertEqual(pastedText(of: [text as NSString, image()]), text)
        }
        let link = item([.URL: "https://example.com/", .string: "Example"])
        XCTAssertEqual(pastedText(of: [link]), "Example")
    }

    func testAnImageAloneIsAnEmptyPaste() {
        XCTAssertEqual(pastedText(of: [image()]), "")
    }

    func testNothingIsPastedWithoutAFileATextOrAnImage() {
        XCTAssertNil(pastedText(of: []))
        XCTAssertNil(pastedText(of: [item([.string: ""])]))
        XCTAssertNil(pastedText(of: [item([.sound: "not one of them"])]))
    }

    func testPasteIsOnWithAFileATextOrAnImage() {
        XCTAssertTrue(read([URL(fileURLWithPath: "/tmp/a") as NSURL]) { $0.canPaste })
        XCTAssertTrue(read(["words" as NSString]) { $0.canPaste })
        XCTAssertTrue(read([image()]) { $0.canPaste })
        XCTAssertFalse(read([]) { $0.canPaste })
        XCTAssertFalse(read([item([.sound: "not one of them"])]) { $0.canPaste })
    }
}
