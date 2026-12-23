import Foundation

/// What git says of the folders that a window's panes are in (GitCheckout), as last read. They are read away from the
/// main thread, since a folder can be on a disk that answers slowly, and all at once, so that the tabs change places once.
final class GitCheckouts {
    /// The folders read, or what was found in them, changed.
    var onChange: (() -> Void)?
    /// By folder, nil for one outside a repository.
    private var found: [String: GitCheckout?] = [:]
    private var reading = false
    /// The folders asked for while others were being read, read once that ends.
    private var queued: Set<String>?

    /// Whether the folder was read, so that no checkout means that it is outside a repository.
    func hasRead(_ folder: String) -> Bool { found[folder] != nil }

    subscript(folder: String) -> GitCheckout? { found[folder] ?? nil }

    /// Reads the folders, in place of those read before.
    func read(_ folders: Set<String>) {
        guard !reading else { return queued = folders }
        reading = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let found = Dictionary(uniqueKeysWithValues: folders.map { ($0, GitCheckout(of: $0)) })
            DispatchQueue.main.async {
                guard let self else { return }
                self.reading = false
                if found != self.found {
                    self.found = found
                    self.onChange?()
                }
                guard let next = self.queued else { return }
                self.queued = nil
                self.read(next)
            }
        }
    }
}
