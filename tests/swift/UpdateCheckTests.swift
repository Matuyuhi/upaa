import CUpaaCore
import XCTest
@testable import UpaaKit

/// Which releases the check tells the app about.
@MainActor
final class UpdateCheckTests: XCTestCase {
    /// Answers in GitHub's place.
    private final class GitHub: URLProtocol {
        static var answer = (status: 200, body: "")
        static var asked = 0

        override class func canInit(with request: URLRequest) -> Bool { request.url?.host == "api.github.com" }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

        override func startLoading() {
            Self.asked += 1
            let response = HTTPURLResponse(url: request.url!, statusCode: Self.answer.status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(Self.answer.body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }

        override func stopLoading() {}
    }

    private static let latestTag = "updateCheck.latestTag", off = "UPAA_NO_UPDATE_CHECK"
    /// The defaults of the tests' own process, put back at the end.
    private var tagBefore: String?
    private var told: [String] = []

    override func setUp() async throws {
        tagBefore = UserDefaults.standard.string(forKey: Self.latestTag)
        UserDefaults.standard.removeObject(forKey: Self.latestTag)
        unsetenv(Self.off)
        GitHub.asked = 0
        URLProtocol.registerClass(GitHub.self)
    }

    override func tearDown() async throws {
        UpdateCheck.stop()
        URLProtocol.unregisterClass(GitHub.self)
        UserDefaults.standard.set(tagBefore, forKey: Self.latestTag)
    }

    /// The tag of a release so many major versions after this one.
    private func tag(_ majors: Int) -> String {
        let major = String(cString: upaa_version()).prefix { $0 != "." }
        return "v\((Int(major) ?? 0) + majors).0.0"
    }

    private func publish(_ tag: String) {
        GitHub.answer = (200, #"{"tag_name": "\#(tag)", "name": "a release"}"#)
    }

    /// Starts the check, as each launch does.
    private func start() {
        UpdateCheck.start { self.told.append($0) }
    }

    /// Until the app has GitHub's answers so far: once their requests are over, one more is asked for, whose answer comes
    /// after theirs.
    private func answered() async {
        for _ in 0..<500 {
            if await URLSession.shared.allTasks.isEmpty { break }
            try? await Task.sleep(for: .milliseconds(10))
        }
        await withCheckedContinuation { answered in UpdateCheck.fetch { _, _ in answered.resume() } }
    }

    func testTellsOfANewerReleaseOnceInEachLaunch() async {
        publish(tag(1))
        start()
        XCTAssertEqual(told, [])
        await answered()
        XCTAssertEqual(told, [tag(1)])

        // The next launch tells of it at once, and not again when GitHub says the same.
        start()
        XCTAssertEqual(told, [tag(1), tag(1)])
        await answered()
        XCTAssertEqual(told, [tag(1), tag(1)])
    }

    func testTellsOfAReleaseNewerThanTheOneItToldOf() async {
        publish(tag(1))
        start()
        await answered()
        told = []
        publish(tag(2))
        start()
        await answered()
        XCTAssertEqual(told, [tag(1), tag(2)])
    }

    func testTellsOfAReleaseThatAnotherUpaaFoundFirst() async {
        publish("v" + String(cString: upaa_version()))
        start()
        await answered()
        // Another upaa that runs keeps what it found in the same defaults (#614).
        publish(tag(1))
        UserDefaults.standard.set(tag(1), forKey: Self.latestTag)
        UpdateCheck.timer?.fire()
        await answered()
        XCTAssertEqual(told, [tag(1)])
        // Not again an hour later, so that Later keeps the notice away.
        UpdateCheck.timer?.fire()
        await answered()
        XCTAssertEqual(told, [tag(1)])
    }

    func testTellsNothingOfAReleaseThatIsNotNewer() async {
        for tag in ["v" + String(cString: upaa_version()), "v0.0.1", "nightly", ""] {
            publish(tag)
            start()
            await answered()
            XCTAssertEqual(told, [], tag)
        }
    }

    func testAnAnswerThatIsNotAReleaseLeavesTheOneItKnows() async {
        publish(tag(1))
        start()
        await answered()
        for answer in [(200, ""), (200, #"{"tag_name": "v9"#), (200, #"{"tag_name": null}"#), (403, #"{"tag_name": "\#(tag(2))"}"#)] {
            told = []
            GitHub.answer = answer
            start()
            await answered()
            XCTAssertEqual(told, [tag(1)], "\(answer)")
        }
    }

    func testTellsNothingOnceStoppedEvenWhenTheAnswerComesLater() async {
        publish(tag(1))
        start()
        UpdateCheck.stop()
        await answered()
        XCTAssertEqual(told, [])
    }

    func testAsksNothingWhereTheEnvironmentTurnsItOff() {
        UserDefaults.standard.set(tag(1), forKey: Self.latestTag)
        setenv(Self.off, "1", 1)
        start()
        XCTAssertEqual(told, [])
        XCTAssertEqual(GitHub.asked, 0)
    }
}
