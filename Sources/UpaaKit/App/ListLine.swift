/// What a line of a ListSheet shows.
enum ListLine {
    case row(Int)
    /// A row for the words found in its conversation, with where.
    case found(Int, FoundPlace)
    /// Over the rows of either kind, while words are typed into a list that looks in conversations too.
    case heading(ListHeading)

    /// The row it opens.
    var row: Int? {
        switch self {
        case .row(let row), .found(let row, _): row
        case .heading: nil
        }
    }
}
