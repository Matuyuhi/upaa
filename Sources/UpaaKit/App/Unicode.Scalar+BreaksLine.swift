extension Unicode.Scalar {
    /// Whether it is a control character, or ends a line for some programs (U+2028).
    var breaksLine: Bool { [.control, .lineSeparator, .paragraphSeparator].contains(properties.generalCategory) }
}
