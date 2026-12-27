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
            for start in stride(from: 0, to: indexes.count, by: Self.atOnce) {
                guard !Task.isCancelled else { return }
                let some = indexes[start ..< min(start + Self.atOnce, indexes.count)]
                let places = await withTaskGroup(of: (Int, FoundPlace?).self) { group in
                    for index in some {
                        group.addTask {
                            let place = Self.place(of: words, in: transcripts[index]) { !Task.isCancelled }
                            return (index, place)
                        }
                    }
                    return await group.reduce(into: [Int: FoundPlace]()) { places, read in places[read.0] = read.1 }
                }
                // Waits for the main thread, so what is found does not pile up there while it has more to do.
                await MainActor.run {
                    guard !Task.isCancelled else { return }
                    for index in some { each(index, places[index]) }
                }
            }
        }
    }

    /// The first message of the conversation with every word, and how many more there are.
    private static func place(of words: SearchWords, in transcript: URL, while goesOn: () -> Bool) -> FoundPlace? {
        var first: String?, count = 0
        FileLines.read(transcript, while: goesOn) { line in
            autoreleasepool {
                for text in ConversationLine.texts(in: line) where words.all(in: text) {
                    first = first ?? text
                    count += 1
                }
            }
        }
        return first.flatMap { FoundPlace(of: words, in: $0, others: count - 1) }
    }
}
