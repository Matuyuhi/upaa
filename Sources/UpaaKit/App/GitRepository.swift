/// A repository the Changes panel can show.
struct GitRepository: Equatable {
    enum Kind {
        /// The one the folder is in.
        case folder
        case submodule
        /// One inside that git does not track, or one in a folder that is not a repository.
        case inside
    }

    var path: String
    /// As listed: the folder's own repository by its name, the others by their path from it.
    var name: String
    var kind: Kind
}
