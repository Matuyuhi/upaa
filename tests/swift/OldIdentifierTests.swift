import XCTest
@testable import UpaaKit

/// What a new bundle identifier takes over from the old one, with two made up in place of upaa's.
final class OldIdentifierTests: XCTestCase {
    private let old = "upaa.tests.old", new = "upaa.tests.new"
    private let library = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let defaults = UserDefaults.standard

    override func setUp() async throws { forget() }

    override func tearDown() async throws {
        forget()
        try? FileManager.default.removeItem(at: library)
    }

    private func forget() {
        for name in [old, new] { defaults.removePersistentDomain(forName: name) }
    }

    private func write(_ text: String, to path: String) throws {
        let url = library.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func read(_ path: String) -> String? {
        try? String(contentsOf: library.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheSettingsAreCopiedAndTheNewOnesWin() {
        defaults.setPersistentDomain(["place": "left", "size": 13], forName: old)
        defaults.setPersistentDomain(["size": 20], forName: new)
        OldIdentifier.copy(from: old, to: new, library: library)
        XCTAssertEqual(defaults.persistentDomain(forName: new) as NSDictionary?, ["place": "left", "size": 20])
        let left = defaults.persistentDomain(forName: old)
        XCTAssertEqual(left?["place"] as? String, "left")
        XCTAssertEqual(left?["size"] as? Int, 13)
    }

    func testTheClosedTabsAndWindowsAreCopiedUnlessTheNewOnesAreThere() throws {
        defaults.setPersistentDomain(["place": "left"], forName: old)
        try write("tabs", to: "Caches/\(old)/closed-tabs/1")
        try write("old windows", to: "Saved Application State/\(old).savedState/data")
        try write("new windows", to: "Saved Application State/\(new).savedState/data")
        OldIdentifier.copy(from: old, to: new, library: library)
        XCTAssertEqual(read("Caches/\(new)/closed-tabs/1"), "tabs")
        XCTAssertEqual(read("Caches/\(old)/closed-tabs/1"), "tabs")
        XCTAssertEqual(read("Saved Application State/\(new).savedState/data"), "new windows")
    }

    func testItIsCopiedOnlyOnce() {
        defaults.setPersistentDomain(["place": "left"], forName: old)
        OldIdentifier.copy(from: old, to: new, library: library)
        defaults.removePersistentDomain(forName: new)
        OldIdentifier.copy(from: old, to: new, library: library)
        XCTAssertNil(defaults.persistentDomain(forName: new)?["place"])
    }

    func testNothingIsCopiedWithoutAnOldOneOrANewIdentifier() {
        OldIdentifier.copy(from: old, to: new, library: library)
        XCTAssertNil(defaults.persistentDomain(forName: new)?.first)
        defaults.setPersistentDomain(["place": "left"], forName: old)
        for same in [old, nil] {
            OldIdentifier.copy(from: old, to: same, library: library)
            XCTAssertEqual(defaults.persistentDomain(forName: old) as NSDictionary?, ["place": "left"], same ?? "none")
        }
    }
}
