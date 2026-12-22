import XCTest
@testable import UpaaKit

/// The ranges that both Config.swift, for the Settings window, and core/src/Config.zig, for reading the file, write
/// down. Where they differ, Settings offers a size that the file does not take.
final class ConfigLimitsTests: XCTestCase {
    func testTheFileTakesTheSizesThatSettingsOffersAndNoOthers() {
        let ranges = [
            ("font-size", Config.fontSizes),
            ("window-width", Double(Config.windowWidths.lowerBound)...Double(Config.windowWidths.upperBound)),
            ("window-height", Double(Config.windowHeights.lowerBound)...Double(Config.windowHeights.upperBound)),
        ]
        for (key, range) in ranges {
            for (size, taken) in [(range.lowerBound - 1, false), (range.lowerBound, true),
                                  (range.upperBound, true), (range.upperBound + 1, false)] {
                XCTAssertEqual(Config(text: "\(key) = \(Int(size))").problems.isEmpty, taken, "\(key) = \(Int(size))")
            }
        }
    }
}
