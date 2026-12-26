import AppKit

/// What a pane shows as text, for VoiceOver and other apps that read the screen (#700): the rows in view, a line that the
/// screen wrapped as one. Places in it count UTF-16, as macOS does, and its lines are the screen's rows.
struct ScreenText {
    let text: String
    /// Where the character of each cell begins, row by row. The cells of an empty row, or after a row's text, are at its end.
    let starts: [UInt32]
    let cols: Int
    /// How many rows have something, from the top.
    let rows: Int
    /// The selected text, or the cursor's place with a length of 0. At the end while the cursor is below the view.
    let selection: NSRange

    static let empty = ScreenText(text: "", starts: [], cols: 0, rows: 0, selection: NSRange(location: 0, length: 0))

    var length: Int { text.utf16.count }

    /// The row that a place is in: of those that begin at it or before, the last.
    func row(at place: Int) -> Int {
        (0..<rows).last { start($0) <= place } ?? 0
    }

    /// A row's text, with the line end if its line does not go on in the next one.
    func range(ofRow row: Int) -> NSRange {
        guard (0..<rows).contains(row) else { return NSRange(location: length, length: 0) }
        return NSRange(location: start(row), length: (row + 1 < rows ? start(row + 1) : length) - start(row))
    }

    /// The whole character at a place, all of its parts.
    func character(at place: Int) -> NSRange {
        guard (0..<length).contains(place) else { return NSRange(location: length, length: 0) }
        return (text as NSString).rangeOfComposedCharacterSequence(at: place)
    }

    /// The character in a cell, or the line end in one after a row's text. For a place past the edges, the nearest cell.
    func character(col: Int, row: Int) -> NSRange {
        guard !starts.isEmpty, cols > 0 else { return character(at: length) }
        let row = min(max(row, 0), starts.count / cols - 1)
        return character(at: Int(starts[row * cols + min(max(col, 0), cols - 1)]))
    }

    func string(in range: NSRange) -> String {
        (text as NSString).substring(with: clipped(range))
    }

    /// The cells a range takes, as the first and last column and row: the whole width when it goes over more than one row.
    /// With a length of 0, the cell it is before. nil with nothing on the screen.
    func cells(of range: NSRange) -> (cols: ClosedRange<Int>, rows: ClosedRange<Int>)? {
        guard let (first, last) = ends(of: range) else { return nil }
        let taken = first.row...last.row
        return (taken.count > 1 ? 0...cols - 1 : first.col...last.col, taken)
    }

    /// The cells a range begins and ends in.
    func ends(of range: NSRange) -> (first: (col: Int, row: Int), last: (col: Int, row: Int))? {
        let range = clipped(range), shown = starts.prefix(rows * cols)
        guard let at = shown.last(where: { $0 <= range.location }), let first = shown.firstIndex(of: at) else { return nil }
        let last = max(first, shown.lastIndex { $0 < NSMaxRange(range) } ?? first)
        return ((first % cols, first / cols), (last % cols, last / cols))
    }

    /// What VoiceOver is told of when this is what a pane shows after last: of the cursor or the selection first, then of the
    /// text, as Terminal.app does.
    func changes(since last: ScreenText?) -> [NSAccessibility.Notification] {
        var changes: [NSAccessibility.Notification] = []
        if selection != last?.selection { changes.append(.selectedTextChanged) }
        if text != last?.text { changes.append(.valueChanged) }
        return changes
    }

    /// The part of a range that is in the text. Another app can ask for any, such as one of a screen from before.
    private func clipped(_ range: NSRange) -> NSRange {
        let start = min(max(range.location, 0), length)
        return NSRange(location: start, length: min(max(range.length, 0), length - start))
    }

    private func start(_ row: Int) -> Int { Int(starts[row * cols]) }
}
