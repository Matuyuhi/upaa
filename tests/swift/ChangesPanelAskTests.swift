import AppKit
import XCTest
@testable import UpaaKit

/// What the Changes panel passes on for Claude Code when a line of a diff is asked about.
@MainActor
final class ChangesPanelAskTests: XCTestCase {
    private var folder: GitFolder!
    private var panel: ChangesPanel!

    override func setUp() async throws {
        folder = try GitFolder()
        panel = ChangesPanel(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
    }

    override func tearDown() async throws { try folder.remove() }

    /// Waits for the read that the action starts.
    private func read(_ action: () throws -> Void) async throws {
        let read = expectation(description: "read")
        panel.onUpdate = { [weak panel] _ in
            panel?.onUpdate = nil
            // The rows are made after this.
            DispatchQueue.main.async { read.fulfill() }
        }
        try action()
        await fulfillment(of: [read], timeout: 10)
    }

    /// The label with the text, and the views it is in, from the inside out.
    private func label(_ text: String) throws -> [NSView] {
        var views: [NSView] = [panel]
        while let view = views.popLast() {
            if (view as? NSTextField)?.stringValue == text {
                return Array(sequence(first: view) { $0.superview })
            }
            views += view.subviews
        }
        return try XCTUnwrap(nil, "no label \(text)")
    }

    func testALineOfACommitGoesWithItsTextAndOneOfTheWorkingTreeWithout() async throws {
        try folder.repository("repo")
        try folder.write("after\n", to: "repo/note.txt")
        var asked: [String] = []
        panel.claude = .idle
        panel.onAsk = { [folder] in asked.append($0.text(in: folder!.path(""))) }
        func ask(_ text: String) throws { _ = try label(text)[0].accessibilityCustomActions()?.first?.handler?() }

        try await read { panel.refresh(directory: folder.path("repo")) }
        try ask("after")
        try await read { try label("first").lazy.compactMap { $0 as? Clickable }.first?.onClick?() }
        try ask("before")
        XCTAssertEqual(asked, [" @repo/note.txt#L1 ", " @repo/note.txt#L1 `+ before` "])
    }
}
