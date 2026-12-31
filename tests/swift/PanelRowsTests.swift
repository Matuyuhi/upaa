import AppKit
import XCTest
@testable import UpaaKit

/// A list of the right panel's rows shown in place of another.
@MainActor
final class PanelRowsTests: XCTestCase {
    private var rows: PanelRows<Character>!
    private var made = ""

    override func setUp() async throws { rows = PanelRows() }

    /// Shows a row for each letter, and returns the ones that were made for it.
    private func show(_ letters: String) -> String {
        made = ""
        rows.show(letters.map { letter in
            PanelRow(key: letter) { [unowned self] in
                self.made.append(letter)
                return NSTextField(labelWithString: String(letter))
            }
        })
        return made
    }

    func testOnlyNewRowsAreMadeAndAllAreInOrder() {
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
            XCTAssertEqual(show(letters), new, letters)
            XCTAssertEqual(rows.stack.arrangedSubviews.map { ($0 as? NSTextField)?.stringValue }, letters.map(String.init),
                           letters)
            // The order VoiceOver reads them in.
            XCTAssertEqual(rows.stack.words, letters.map(String.init), letters)
        }
    }

    func testEachRowIsAsWideAsTheStackAndHasItsSpaceAbove() {
        let tops: [Character: CGFloat] = ["a": 7, "b": 3, "c": 11]
        rows.stack.orientation = .vertical
        rows.stack.spacing = 0
        rows.stack.widthAnchor.constraint(equalToConstant: 100).isActive = true
        for letters in ["abc", "cab", "ba"] {
            rows.show(letters.map { letter in
                PanelRow(key: letter, inset: 5, top: tops[letter]!) {
                    let view = NSView()
                    view.heightAnchor.constraint(equalToConstant: 10).isActive = true
                    return view
                }
            })
            rows.stack.layoutSubtreeIfNeeded()
            let views = rows.stack.arrangedSubviews
            XCTAssertEqual(views.map(\.frame.width), views.map { _ in 90 }, letters)
            for (letter, (above, below)) in zip(letters.dropFirst(), zip(views, views.dropFirst())) {
                XCTAssertEqual(above.frame.minY - below.frame.maxY, tops[letter]!, accuracy: 0.5, "\(letters) \(letter)")
            }
        }
    }
}
