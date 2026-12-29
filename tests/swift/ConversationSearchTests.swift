import XCTest
@testable import UpaaKit

/// Looking for words in transcripts in the background.
@MainActor
final class ConversationSearchTests: XCTestCase {
    private var folder: TranscriptFolder!
    /// What the search gave for a transcript.
    private struct Given {
        let index: Int
        let text: String?
        let others: Int?
    }

    private var given: [Given] = []

    override func setUp() async throws {
        folder = try TranscriptFolder()
        given = []
    }

    override func tearDown() async throws {
        folder.remove()
    }

    private func start(_ search: ConversationSearch, _ words: String, in indexes: [Int]) {
        search.start(SearchWords(words), in: indexes) { [weak self] index, place in
            self?.given.append(Given(index: index, text: place?.text, others: place?.others))
        }
    }

    func testEachConversationGivesItsFirstPlaceInTheOrderAsked() throws {
        let search = ConversationSearch([
            try folder.transcript("a", ["the cursor blinks", "no", "The CURSOR again", "cursor cursor"]),
            try folder.transcript("b", ["nothing here"]),
            try folder.transcript("c", ["blinks", "a cursor", "a cursor that blinks"]),
        ])
        start(search, "cursor blinks", in: [2, 1, 0])
        wait(for: "every conversation") { given.count == 3 }
        XCTAssertEqual(given.map(\.index), [2, 1, 0])
        // Every word in one message.
        XCTAssertEqual(given.map(\.text), ["a cursor that blinks", nil, "the cursor blinks"])
        start(search, "cursor", in: [0])
        wait(for: "the conversation again") { given.count == 4 }
        XCTAssertEqual(given.last?.others, 2)
    }

    /// Those read while a long one is not done wait for it.
    func testALongConversationKeepsItsPlaceInTheOrder() throws {
        var files = [try folder.transcript("long", [String](repeating: "a word", count: 20_000))]
        files += try (1 ..< 20).map { try folder.transcript("\($0)", ["a word"]) }
        let search = ConversationSearch(files)
        start(search, "word", in: Array(files.indices))
        wait(for: "every conversation") { given.count == files.count }
        XCTAssertEqual(given.map(\.index), Array(files.indices))
        XCTAssertEqual(given.map(\.others), [19_999] + [Int](repeating: 0, count: 19))
    }

    func testABrokenOrMissingTranscriptDoesNotStopTheOthers() throws {
        let long = #"{"type":"user","message":{"content":""# + String(repeating: "word ", count: FileLines.longest / 5)
        let search = ConversationSearch([
            folder.url.appendingPathComponent("gone"),
            folder.url,
            try folder.transcript("broken", ["the word"], then: "{\u{0}\n]]\n" + TranscriptFolder.line("a word") + #"{"type":"user","mess"#),
            try folder.transcript("long", ["the word"], then: long + "\n" + TranscriptFolder.line("a word")),
            try folder.transcript("empty", []),
            try folder.transcript("whole", ["word"]),
        ])
        start(search, "word", in: Array(0 ..< 6))
        wait(for: "every transcript") { given.count == 6 }
        XCTAssertEqual(given.map(\.others), [nil, nil, 1, 1, nil, 0])
    }

    /// Claude Code goes on writing in one while it is read, and deletes one after 30 days.
    func testATranscriptThatGrowsShrinksOrGoesMeanwhileIsReadToAnEnd() throws {
        let lines = [String](repeating: "a word", count: 30_000)
        let files = try ["grows", "shrinks", "goes"].map { try folder.transcript($0, lines) }
        let search = ConversationSearch(files)
        start(search, "word", in: [0, 1, 2])
        let grows = try FileHandle(forWritingTo: files[0]), shrinks = try FileHandle(forWritingTo: files[1])
        var written = 0
        wait(for: "every transcript") {
            written += 1
            _ = try? grows.seekToEnd()
            try? grows.write(contentsOf: Data(TranscriptFolder.line("a word").utf8))
            try? shrinks.truncate(atOffset: UInt64(max(0, 1_000_000 - 100_000 * written)))
            if written == 5 { try? FileManager.default.removeItem(at: files[2]) }
            return given.count == 3
        }
        XCTAssertEqual(given.map(\.index), [0, 1, 2])
        XCTAssertGreaterThanOrEqual(given[0].others ?? 0, lines.count - 1)
    }

    func testANewSearchOrAStopEndsTheOneBefore() throws {
        let search = ConversationSearch(try (0 ..< 20).map { try folder.transcript("\($0)", ["one", "two"]) })
        start(search, "one", in: Array(0 ..< 20))
        wait(for: "the first of them") { !given.isEmpty }
        start(search, "two", in: [3])
        given = []
        wait(for: "the new one") { !given.isEmpty }
        XCTAssertEqual(given.map(\.text), ["two"])

        start(search, "one", in: Array(0 ..< 20))
        wait(for: "the first of them") { given.count > 1 }
        search.stop()
        given = []
        // Another search started now ends after anything that the one stopped could still give.
        let other = ConversationSearch([try folder.transcript("other", ["one"])])
        start(other, "one", in: [0])
        wait(for: "the other search") { !given.isEmpty }
        XCTAssertEqual(given.count, 1)
    }
}
