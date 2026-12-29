import Foundation

/// Looks for words in what was said in Claude Code sessions, reading their transcripts in the background, a few at a time.
/// Nothing is kept of them, and nothing is read until words are looked for.
final class ConversationSearch {
    /// How long the words must stay the same before the reading starts, so that typing does not start it at each letter.
    private static let pause = Duration.milliseconds(150)
    /// How many transcripts are read at the same time.
    private static let atOnce = 4

    private let transcripts: [URL]
    private var task: Task<Void, Never>?

    init(_ transcripts: [URL]) {
        self.transcripts = transcripts
    }

    deinit {
        stop()
    }

    /// Ends the search before, if it goes on: it gives nothing more.
    func stop() {
        task?.cancel()
    }

    /// Looks in the transcripts with these indexes, in that order, instead of what was looked for before. each gets every
    /// one of them on the main thread once it was read, with the place found in it, if any.
    func start(_ words: SearchWords, in indexes: [Int], each: @escaping (Int, FoundPlace?) -> Void) {
        stop()
        task = Task.detached(priority: .userInitiated) { [transcripts] in
            try? await Task.sleep(for: Self.pause)
            await withTaskGroup(of: (Int, FoundPlace?).self) { group in
                /// How many were started and given, in the order asked, and what was read before one that comes earlier.
                var started = 0, given = 0, waiting: [Int: FoundPlace?] = [:]
                func startNext() {
                    guard started < indexes.count else { return }
                    group.addTask { [started] in
                        (started, Self.place(of: words, in: transcripts[indexes[started]]) { !Task.isCancelled })
                    }
                    started += 1
                }
                for _ in 0 ..< Self.atOnce { startNext() }
                while let (at, place) = await group.next(), !Task.isCancelled {
                    startNext()
                    waiting[at] = place
                    var ready: [(index: Int, place: FoundPlace?)] = []
                    while let place = waiting.removeValue(forKey: given) {
                        ready.append((indexes[given], place))
                        given += 1
                    }
                    guard !ready.isEmpty else { continue }
                    // Waits for the main thread, so what is found does not pile up there while it has more to do.
                    await MainActor.run { [ready] in
                        guard !Task.isCancelled else { return }
                        for read in ready { each(read.index, read.place) }
                    }
                }
            }
        }
    }

    /// The first message of the conversation with every word, and how many more there are.
    private static func place(of words: SearchWords, in transcript: URL, while goesOn: () -> Bool) -> FoundPlace? {
        var first: String?, count = 0
        FileLines.read(transcript, while: goesOn) { line in
            autoreleasepool {
                for text in ConversationLine.texts(in: line, with: words) {
                    first = first ?? text
                    count += 1
                }
            }
        }
        return first.flatMap { FoundPlace(of: words, in: $0, others: count - 1) }
    }
}
