import XCTest
@testable import UpaaKit

/// Which panes a launch offers, of those that the upaas before it and beside it kept (#589).
final class KeptPanesTests: XCTestCase {
    private let domain = "upaa.tests.kept-panes"
    private let key = "claude-sessions"
    private var defaults: UserDefaults!
    /// The names of the upaas that run.
    private var running: Set<String> = []

    override func setUpWithError() throws {
        defaults = try XCTUnwrap(UserDefaults(suiteName: domain))
        defaults.removePersistentDomain(forName: domain)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: domain)
    }

    /// An upaa that starts, and what it offers.
    private func launch(_ name: String) -> (kept: KeptPanes, offered: [LastPane]) {
        running.insert(name)
        let kept = KeptPanes(in: defaults, as: name, runs: { [unowned self] in self.running.contains($0) })
        return (kept, kept.takeOver())
    }

    /// A shell in the folder, which names its tab too.
    private func shell(_ folder: String, window: Int = 0) -> LastPane {
        LastPane(session: nil, cwd: folder, colors: TabColors(), window: window, tab: folder, index: 0, places: [])
    }

    func testWithOneUpaaALaunchOffersWhatTheLastOneKept() {
        let panes = [shell("/a"), shell("/b", window: 2), shell("/c")]
        for quitting in [true, false] {
            launch("first").kept.keep(panes, quitting: quitting)
            running = []
            XCTAssertEqual(launch("second").offered.map(\.entries), panes.map(\.entries), "quitting: \(quitting)")
            running = []
        }
    }

    func testWhatAnOlderUpaaKeptIsOffered() {
        let old = [["cwd": "/a", "tab": "a"], ["cwd": "/b", "tab": "b", "window": "1"], ["session": "c", "cwd": "/c"]]
        defaults.set(old, forKey: key)
        XCTAssertEqual(launch("new").offered.map(\.entries), old)
    }

    func testOnlyTheTabsOfAnUpaaThatEndedAreOffered() {
        let first = launch("first").kept, other = launch("other").kept
        first.keep([shell("/first")])
        other.keep([shell("/other")])
        // Its process is still there, and the other goes on keeping its own.
        first.keep([shell("/first")], quitting: true)
        other.keep([shell("/other"), shell("/more")])
        XCTAssertEqual(launch("next").offered.map(\.cwd), ["/first"])
        XCTAssertEqual(launch("after").offered.map(\.cwd), [], "the one before has them")
        running = []
        XCTAssertEqual(launch("last").offered.map(\.cwd), ["/first", "/other", "/more"])
    }

    func testTheTabsOfSeveralComeInWindowsOfTheirOwn() {
        let first = launch("first").kept, other = launch("other").kept
        first.keep([shell("/a"), shell("/b", window: 1), shell("/c")])
        other.keep([shell("/d"), shell("/e", window: 2)])
        running = []
        let offered = launch("next").offered
        XCTAssertEqual(offered.map(\.cwd), ["/d", "/e", "/a", "/b", "/c"], "the one that changed its own last is first")
        XCTAssertEqual(offered.map(\.window), [0, 2, 3, 1, 3])
    }

    /// An older upaa takes the others' tabs for its own.
    func testATabThatTwoKeptComesOnce() {
        launch("first").kept.keep([shell("/a"), shell("/b")])
        let entries = defaults.array(forKey: key) ?? []
        defaults.set([shell("/a").entries, shell("/old").entries] + entries, forKey: key)
        running = []
        XCTAssertEqual(launch("next").offered.map(\.cwd), ["/a", "/b", "/old"])
    }

    func testTheTabsOfTheOthersAreThoseOfTheOnesThatRun() {
        let ids = (0..<3).map { _ in UUID() }
        let upaas = ["ended", "running", "this"].map { launch($0).kept }
        for (upaa, id) in zip(upaas, ids) {
            upaa.keep([LastPane(session: nil, cwd: "/", colors: TabColors(), window: 0, tab: id.uuidString, index: 0, places: [])])
        }
        running.remove("ended")
        _ = upaas[2].takeOver()
        XCTAssertEqual(upaas[2].tabsOfOthers, [ids[1]])
    }

    func testWhatIsNoRecordIsPassedOver() {
        for broken in ["text", [1, 2], [["tab": "a"]], [["cwd": 1]], [String]()] as [Any] {
            defaults.set(broken, forKey: key)
            let (kept, offered) = launch("this")
            XCTAssertEqual(offered.count, 0, "\(broken)")
            kept.keep([shell("/a")])
            running = []
            XCTAssertEqual(launch("next").offered.map(\.cwd), ["/a"], "\(broken)")
            running = []
        }
    }
}
