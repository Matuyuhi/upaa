import XCTest
@testable import UpaaKit

/// The language line of the config file, put into the app's own defaults, where macOS reads an app's language.
final class ConfigLanguageTests: XCTestCase {
    private let domain = "upaa.tests.language"
    private var defaults: UserDefaults!

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defaults.removePersistentDomain(forName: domain)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: domain)
    }

    /// The languages that the app has of its own after upaa started with each of the configs in turn, nil for none.
    private func languages(after configs: [String]) -> [String]? {
        for text in configs { Config(text: text).applyLanguage(in: defaults, domain: domain) }
        return defaults.persistentDomain(forName: domain)?["AppleLanguages"] as? [String]
    }

    func testTheFilesLanguageIsTheAppsUntilTheLineIsGone() {
        XCTAssertNil(languages(after: [""]))
        XCTAssertEqual(languages(after: ["language = ja"]), ["ja"])
        XCTAssertEqual(languages(after: ["language = en"]), ["en"])
        XCTAssertNil(languages(after: [""]))
        XCTAssertEqual(defaults.persistentDomain(forName: domain)?.count ?? 0, 0, "something of upaa's is left")
    }

    func testTheLanguageChosenInSystemSettingsComesBack() {
        defaults.set(["fr"], forKey: "AppleLanguages")
        XCTAssertEqual(languages(after: [""]), ["fr"])
        XCTAssertEqual(languages(after: ["language = ja", "language = ja", "language = en"]), ["en"])
        XCTAssertEqual(languages(after: [""]), ["fr"])
    }
}
