import CUpaaCore
import XCTest
@testable import UpaaKit

/// Which version on the disk counts as installed while an older upaa runs, with folders made up in place of apps (#605).
@MainActor
final class InstalledVersionTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("upaa-installed-\(UUID().uuidString)")
    private let running = String(cString: upaa_version()), newer = "99.0.0"

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func app(in place: String) -> URL { folder.appendingPathComponent("\(place)/upaa.app") }

    private func info(_ version: String) -> String {
        #"<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict><key>CFBundleShortVersionString</key>"#
            + "<string>\(version)</string></dict></plist>"
    }

    private func write(_ info: String, to app: URL) throws {
        let contents = app.appendingPathComponent("Contents")
        try FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
        try Data(info.utf8).write(to: contents.appendingPathComponent("Info.plist"))
    }

    /// Replaces the app as install.sh does: unpacked elsewhere, the old one removed, and the new one moved there.
    private func install(_ version: String, at app: URL) throws {
        let unpacked = self.app(in: "unpacked")
        try write(info(version), to: unpacked)
        try FileManager.default.removeItem(at: app)
        try FileManager.default.moveItem(at: unpacked, to: app)
    }

    func testOnlyAVersionNewerThanTheOneThatRunsCounts() throws {
        let app = app(in: "home")
        XCTAssertNil(InstalledVersion.newer(at: app), "no app, as after an install that failed halfway")
        let cases = [info(newer): "v99.0.0", info(running): nil, info("0.0.1"): nil, info("nightly"): nil, info(""): nil,
                     String(info(newer).dropLast(20)): nil, #"<plist version="1.0"><dict/></plist>"#: nil, "": nil]
        for (info, tag) in cases {
            try write(info, to: app)
            XCTAssertEqual(InstalledVersion.newer(at: app), tag, info)
        }
    }

    func testTheUpaaThatWasReplacedIsToldAndOneInstalledElsewhereIsNot() throws {
        let replaced = app(in: "home"), other = app(in: "elsewhere")
        for app in [replaced, other] { try write(info(running), to: app) }
        var told: String?, toldOther: String?
        let watch = InstalledVersion(of: replaced) { told = $0 }
        let watchOther = InstalledVersion(of: other) { toldOther = $0 }
        XCTAssertNil(told)
        try install(newer, at: replaced)
        wait(for: "word of the installed version") { told == "v99.0.0" }
        XCTAssertNil(toldOther)
        // Back to the version that runs.
        try install(running, at: replaced)
        wait(for: "word that it is gone") { told == nil }
        withExtendedLifetime((watch, watchOther)) {}
    }

    func testAVersionInstalledBeforeItLooksIsToldAtOnce() throws {
        let app = app(in: "home")
        try write(info(newer), to: app)
        var told: String?
        let watch = InstalledVersion(of: app) { told = $0 }
        XCTAssertEqual(told, "v99.0.0")
        withExtendedLifetime(watch) {}
    }
}
