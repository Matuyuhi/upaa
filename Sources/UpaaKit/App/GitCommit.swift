import Foundation

/// A commit the Changes panel lists.
struct GitCommit: Equatable {
    /// The short hash, which also picks the commit.
    var hash: String
    var subject: String
    var date: Date
}
