import CUpaaCore
import XCTest
@testable import UpaaKit

/// What About upaa says of the version, for each answer of GitHub's (#612).
@MainActor
final class AppDelegateAboutTests: XCTestCase {
    private let running = "v" + String(cString: upaa_version())

    private func line(latest: String?, known: String? = nil, installed: String? = nil, installing: Bool = false) -> String {
        var update = UpdateState(canInstall: true)
        update.tag = known
        update.found(installed: installed)
        update.installing = installing
        return AppDelegate.aboutLine(latest: latest, update).text
    }

    func testItSaysWhetherANewerVersionIsOut() {
        XCTAssertEqual(line(latest: "v99.0.0", known: "v99.0.0"), "v99.0.0 is available")
        XCTAssertEqual(line(latest: running), "This is the latest version")
        XCTAssertEqual(line(latest: nil), "Could not check for a new version")
    }

    func testAnInstalledVersionNeedsOnlyTheRestartWhateverGitHubSays() {
        for latest in ["v99.0.0", running, nil] {
            XCTAssertEqual(line(latest: latest, known: "v99.0.0", installed: "v99.0.0"), "Restart to use 99.0.0", latest ?? "no answer")
        }
    }

    func testAVersionNewerThanTheInstalledOneAndOneBeingInstalledAreAvailable() {
        XCTAssertEqual(line(latest: "v99.1.0", known: "v99.1.0", installed: "v99.0.0"), "v99.1.0 is available")
        XCTAssertEqual(line(latest: "v99.0.0", known: "v99.0.0", installed: "v99.0.0", installing: true), "v99.0.0 is available")
    }
}
