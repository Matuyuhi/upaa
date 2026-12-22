import AppKit
import XCTest
@testable import UpaaKit

/// Which Option key types as Alt (macos-option-as-alt).
final class ConfigOptionAsAltTests: XCTestCase {
    func testTheSettingChoosesTheOptionKeyThatIsAlt() {
        // The bits IOKit sets for the key's side (NX_DEVICELALTKEYMASK, NX_DEVICERALTKEYMASK).
        let left = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | 0x20)
        let right = NSEvent.ModifierFlags(rawValue: NSEvent.ModifierFlags.option.rawValue | 0x40)
        for (setting, leftIsAlt, rightIsAlt) in [("false", false, false), ("true", true, true), ("left", true, false),
                                                 ("right", false, true)] {
            let config = Config(text: "macos-option-as-alt = \(setting)")
            XCTAssertEqual(config.optionIsAlt(left), leftIsAlt, setting)
            XCTAssertEqual(config.optionIsAlt(right), rightIsAlt, setting)
            // With both down, the right one counts.
            XCTAssertEqual(config.optionIsAlt(left.union(right)), rightIsAlt, setting)
            XCTAssertFalse(config.optionIsAlt([.shift, .command]), setting)
        }
    }
}
