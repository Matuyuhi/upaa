import XCTest
@testable import UpaaKit

/// Who gets each key, by what macOS told of it. The cases are from logs of macOS 27's own Japanese input on a CI Mac.
final class CompositionTests: XCTestCase {
    /// What macOS does while it is asked about a key.
    private enum Told { case inserts(String), leaves }
    /// More than macOS waits.
    private static let late = Composition.timeout + 0.1

    private var composition = Composition()

    /// Presses a key, and says who has it. Marked is whether there is marked text before and after it.
    private func press(_ own: String, _ told: [Told] = [], marked: (Bool, Bool) = (false, false),
                       after seconds: TimeInterval = 0, isRepeat: Bool = false, hasControl: Bool = false) -> KeyOwner {
        composition.begin(CompositionKey(own: own, isLetter: own >= " ", isRepeat: isRepeat, hasControl: hasControl,
                                         asked: 0, wasMarked: marked.0))
        for told in told {
            switch told {
            case .inserts(let text): XCTAssertNil(composition.insert(text))
            case .leaves: composition.leave()
            }
        }
        return composition.end(now: seconds, isMarked: marked.1)
    }

    /// K and A, which the input method shows as か.
    private func compose() {
        XCTAssertEqual(press("k", marked: (false, true)), .inputMethod(enters: ""))
        XCTAssertEqual(press("a", marked: (true, true)), .inputMethod(enters: ""))
    }

    /// As from the character viewer, before the first key and after one.
    func testTheProgramGetsTextWithoutAKeyAtOnce() {
        XCTAssertEqual(composition.insert("😀"), "😀")
        XCTAssertEqual(press("a", [.inserts("a")]), .program("a"))
        XCTAssertEqual(composition.insert("😀"), "😀")
    }

    func testLeavingWithoutAKeyEndsTheComposition() {
        compose()
        composition.leave()
        XCTAssertEqual(press("\r", [.leaves], after: Self.late), .program(""))
    }

    func testTheProgramGetsWhatNoInputMethodTakes() {
        XCTAssertEqual(press("a", [.inserts("a")]), .program("a"))
        XCTAssertEqual(press("\r", [.leaves]), .program(""))
        // macOS says nothing of these.
        XCTAssertEqual(press("\u{11}", hasControl: true), .program(""))
        XCTAssertEqual(press("j", isRepeat: true), .program(""))
    }

    func testTheProgramGetsOnlyTheTextThatIsEntered() {
        compose()
        XCTAssertEqual(press("\r", [.inserts("か")], marked: (true, false)), .inputMethod(enters: "か"))
        XCTAssertEqual(press("\r", [.leaves]), .program(""))
        // Option-E and E, and Korean: the text is the key's own.
        XCTAssertEqual(press("", marked: (false, true)), .inputMethod(enters: ""))
        XCTAssertEqual(press("é", [.inserts("é")], marked: (true, false)), .inputMethod(enters: "é"))
        XCTAssertEqual(press("ㅋ", [.inserts("ㅋ")], marked: (true, true)), .inputMethod(enters: "ㅋ"))
    }

    func testKeysWithoutAnAnswerStayWithTheInputMethodThatComposes() { // #653
        for seconds in [0.16, Self.late] {
            composition = Composition()
            compose()
            XCTAssertEqual(press(" ", [.inserts(" ")], marked: (true, false), after: seconds), .inputMethod(enters: ""))
            XCTAssertEqual(press(" ", [.inserts(" ")], after: Self.late), .inputMethod(enters: ""))
            XCTAssertEqual(press("\r", [.leaves], after: Self.late), .inputMethod(enters: ""))
            XCTAssertEqual(press("\r"), .inputMethod(enters: ""))
            XCTAssertEqual(press("\r", [.inserts("か")]), .program("か"))
            XCTAssertEqual(press("\r", [.leaves]), .program(""))
        }
    }

    func testKeysWithoutAnAnswerReachTheProgramOnceTheTextIsEnteredOrLeftOut() { // #660
        compose()
        XCTAssertEqual(press("\r", [.inserts("か")], marked: (true, false)), .inputMethod(enters: "か"))
        XCTAssertEqual(press("\r", [.leaves], after: Self.late), .program(""))
        compose()
        XCTAssertEqual(press("\u{1B}", marked: (true, false)), .inputMethod(enters: ""))
        XCTAssertEqual(press("\r", [.leaves], after: Self.late), .program(""))
    }

    func testKeysWithoutAnAnswerReachTheProgramOnceTheTextIsEnteredWithoutAKey() { // #663
        compose()
        // As when the input source is changed.
        XCTAssertEqual(composition.insert("か"), "か")
        XCTAssertEqual(press("\r", [.leaves], after: Self.late), .program(""))
    }

    func testConvertingWithAControlKeyStaysWithTheInputMethodThatComposes() { // #676
        // An input method that is only being started: macOS says nothing of the keys, and the marked text comes later.
        XCTAssertEqual(press("k"), .inputMethod(enters: ""))
        XCTAssertEqual(press("a"), .inputMethod(enters: ""))
        for own in ["\n", "\u{0B}", "\u{0C}"] {
            XCTAssertEqual(press(own, hasControl: true), .inputMethod(enters: ""))
        }
        // Control-C.
        XCTAssertEqual(press("\u{03}", hasControl: true), .program(""))
        XCTAssertEqual(press("\r", [.inserts("か")]), .program("か"))
        XCTAssertEqual(press("\n", hasControl: true), .program(""))
    }

    func testReturnEntersTheTextThatTheInputMethodForgotAndEscapeLeavesItOut() { // #687
        for (own, isEntered) in [("\r", true), ("\u{03}", true), ("\u{1B}", false)] {
            for told in [Told.inserts(own), .leaves] {
                compose()
                // Its text may still come after a Space that it did not take, so that enters nothing.
                XCTAssertEqual(press(" ", [.inserts(" ")], marked: (true, true)), .inputMethod(enters: ""))
                XCTAssertEqual(press(own, [told], marked: (true, true)), .shownText(isEntered: isEntered))
                XCTAssertEqual(press(own, [.leaves]), .program(""))
            }
        }
        // Control-C has the character of the keypad's Enter.
        compose()
        XCTAssertEqual(press("\u{03}", [.leaves], marked: (true, true), hasControl: true), .inputMethod(enters: ""))
    }

    func testTheTextThatShowsStaysWhileTheInputMethodMayHaveIt() { // #687
        // It closes its candidates, or it does not answer in time.
        let waiting: [([Told], TimeInterval)] = [([], 0), ([.leaves], Self.late), ([.inserts("\r")], Self.late)]
        for (told, seconds) in waiting {
            compose()
            let owner = press("\r", told, marked: (true, true), after: seconds)
            guard case .inputMethod = owner else { return XCTFail("\(owner) after \(told)") }
            XCTAssertEqual(press("\r", [.inserts("か")], marked: (true, false)), .inputMethod(enters: "か"))
        }
    }

    func testOnlyAKeysOwnSpaceReturnOrEnterLeavesTheMarkedText() { // #687
        let inserted: [(own: String, text: String, isMarked: Bool, isUntaken: Bool)] = [
            (" ", " ", true, true), ("\r", "\r", true, true), ("\u{03}", "\u{03}", true, true),
            // Nothing composed; entered by the input method, also a letter as it is; an accent; and keys that end it.
            (" ", " ", false, false), ("\r", "か", true, false), ("ㅋ", "ㅋ", true, false), (" ", "´", true, false),
            ("\u{1B}", "\u{1B}", true, false),
        ]
        for key in inserted {
            composition.begin(CompositionKey(own: key.own, isLetter: key.own >= " ", asked: 0, wasMarked: key.isMarked))
            XCTAssertEqual(composition.isUntaken(key.text), key.isUntaken, "\(key)")
        }
        // Korean enters what it composed before the Space.
        XCTAssertNil(composition.insert("한"))
        XCTAssertFalse(composition.isUntaken(" "))
    }
}
