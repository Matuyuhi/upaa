extension String {
    /// Text someone else wrote, to show among upaa's own words: on one line, without control characters and without what
    /// changes the direction of the words around it.
    var plainLine: String {
        var text = self
        text.unicodeScalars.removeAll {
            $0.properties.isBidiControl || [.control, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory)
        }
        return text
    }
}
