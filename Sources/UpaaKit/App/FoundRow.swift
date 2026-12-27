import AppKit

/// A row of a ListSheet with the words found in its conversation on a second line, across the columns: where they are, and
/// how many more places there are.
final class FoundRow: BlueRow {
    static let height: CGFloat = 39
    /// The middle of each line, from the row's top.
    static let firstLine: CGFloat = 12.5
    private static let secondLine: CGFloat = 28.5

    private let line: FoundLine

    /// inset is where the first line's text starts, from the row's edge.
    init(_ place: FoundPlace, inset: CGFloat) {
        line = FoundLine(place)
        super.init(frame: .zero)
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            line.centerYAnchor.constraint(equalTo: topAnchor, constant: Self.secondLine),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    /// The table tells only the cells in its columns what they are drawn on.
    override var isSelected: Bool {
        didSet { line.backgroundStyle = interiorBackgroundStyle }
    }
}
