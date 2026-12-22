import Foundation

/// Reading a folder with git.
extension GitChanges {
    /// The folder's repository and those inside it (or, outside one, those in the folder), and the state of the one
    /// shown: chosen when it is in this home, or else the first. shown is the repository shown now: limit is for its
    /// list, so another one lists commitStep.
    static func read(directory: String, chosen: (home: String, path: String)?, selected: String?, commit: String?,
                     limit: Int, shown: String?, whole: Bool) -> GitChanges? {
        let top = Git.run(["rev-parse", "--show-toplevel"], in: directory)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let folderRoot = top?.isEmpty == false ? top : nil
        let home = folderRoot ?? directory
        let homeSubmodules = folderRoot.map(Self.submodules(in:)) ?? []
        let homeStatus = folderRoot.map { Self.status(in: $0, submodules: homeSubmodules) }
        let homeWorking = homeStatus?.files ?? []
        var repositories: [GitRepository]
        if let folderRoot {
            let inside = homeSubmodules.map { ($0.path, GitRepository.Kind.submodule) }
                + homeWorking.filter { $0.isRepository && $0.isNew }.map { (String($0.path.dropLast()), GitRepository.Kind.inside) }
            repositories = [GitRepository(path: folderRoot, name: (folderRoot as NSString).lastPathComponent, kind: .folder)]
                + inside.sorted { $0.0 < $1.0 }.map {
                    GitRepository(path: (folderRoot as NSString).appendingPathComponent($0.0), name: $0.0, kind: $0.1)
                }
        } else {
            repositories = repositoriesInside(directory)
        }
        let picked = chosen.flatMap { chosen -> GitRepository? in
            guard chosen.home == home, chosen.path.hasPrefix(home + "/") else { return nil }
            if let listed = repositories.first(where: { $0.path == chosen.path }) { return listed }
            // One inside a repository inside, opened from its chip, is listed while it shows.
            guard FileManager.default.fileExists(atPath: chosen.path + "/.git") else { return nil }
            let deeper = GitRepository(path: chosen.path, name: String(chosen.path.dropFirst(home.count + 1)), kind: .inside)
            repositories.append(deeper)
            return deeper
        }
        guard let root = (picked ?? repositories.first)?.path else { return nil }
        let limit = root == shown ? limit : commitStep
        let status = (root == folderRoot ? homeStatus : nil) ?? Self.status(in: root, submodules: submodules(in: root))
        let (branch, working, settings) = status
        // One more than listed, to know whether there are earlier ones. Fields: short hash, commit time, subject.
        var commits = (Git.run(["log", "-n", String(limit + 1), "--format=%h%x09%ct%x09%s"], in: root) ?? "")
            .split(separator: "\n").compactMap { line -> GitCommit? in
                let fields = line.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
                guard fields.count == 3, let time = TimeInterval(fields[1]) else { return nil }
                return GitCommit(hash: String(fields[0]), subject: String(fields[2]),
                                 date: Date(timeIntervalSince1970: time))
            }
        let more = commits.count > limit
        commits = Array(commits.prefix(limit))
        // A commit no longer listed (the branch changed) gives way to the working tree.
        let commit = commits.first { $0.hash == commit }?.hash
        // A merge's changes are those from its first parent, as on the branch it was merged into.
        let inCommit = ["show"] + Git.ownDiff + ["--diff-merges=first-parent", "--format="]
        let files = commit.map { commit in
            // Ended by a NUL each, since git otherwise writes a name that is not ASCII in quotes and as numbers.
            (Git.run(inCommit + ["--name-only", "-z", commit], in: root) ?? "").split(separator: "\0").map {
                // A submodule's change in a commit is the commit it moved to, which its diff shows.
                ChangedFile(path: String($0), isNew: false)
            }
        } ?? working
        // A repository inside has no diff of its own here.
        let diffable = files.filter { !$0.isRepository }
        let pick = diffable.first { $0.path == selected } ?? diffable.first
        var diff: [DiffLine] = []
        var cut = false
        // The whole diff reads the files one at a time until it has enough lines.
        let shown = whole ? diffable : pick.map { [$0] } ?? []
        for file in shown {
            guard diff.count < maxDiffLines else {
                cut = true
                break
            }
            let text = if let commit {
                Git.run(inCommit + [commit, "--", file.path], in: root)
            } else if file.isNew {
                Git.run(["diff"] + Git.ownDiff + ["--no-index", "--", "/dev/null", file.path], in: root, settings)
            } else {
                Git.run(["diff"] + Git.ownDiff + [Self.submoduleHeads, "HEAD", "--", file.path], in: root, settings)
            }
            if whole { diff.append(DiffLine(text: Substring(file.path), file: file.path, line: nil)) }
            diff += numbered(text ?? "", file: file.path)
        }
        let folderBranch = homeStatus?.branch
        return GitChanges(home: home, repositories: repositories, root: root, branch: branch, folderBranch: folderBranch,
                          changed: working.count, commits: commits, more: more, commit: commit,
                          files: files, selected: pick?.path, whole: whole,
                          diff: Array(diff.prefix(maxDiffLines)), cut: cut || diff.count > maxDiffLines)
    }

    /// A file's diff from its first hunk on (the header lines before it are left out), each line with the line of the
    /// file it is at. A hunk's @@ line names where it starts in the file, as +start,count.
    private static func numbered(_ text: String, file: String) -> [DiffLine] {
        var next = 1
        // An empty line is a context line where diff.suppressBlankEmpty is set; only the one after the last newline is not.
        // In a file with Windows line endings, "\r\n" is one character to Swift.
        var lines = text.split(omittingEmptySubsequences: false) { $0 == "\n" || $0 == "\r\n" }
        if lines.last?.isEmpty == true { lines.removeLast() }
        return lines.drop { !$0.hasPrefix("@@") }.map { line in
            if line.hasPrefix("@@"),
               let start = line.split(separator: " ").first(where: { $0.hasPrefix("+") })?.dropFirst().prefix(while: \.isNumber) {
                next = Int(start) ?? next
            }
            // A deleted file's hunk starts at 0.
            let at = max(next, 1)
            if line.isEmpty || line.hasPrefix(" ") || line.hasPrefix("+") { next += 1 }
            return DiffLine(text: line, file: file, line: at)
        }
    }

    /// The branch of the repository at root (nil on a detached HEAD), and the files its working tree changes from HEAD,
    /// new ones included, from one git status rather than one git each (#297). Before the first commit every file is
    /// new. A repository inside, which git lists as a folder ending in / when it does not track it, or by its path when
    /// it is one of the submodules, is marked. settings are the repository's Git.ownSettings, for its diffs too.
    static func status(in root: String, submodules: [GitSubmodule])
        -> (branch: String?, files: [ChangedFile], settings: Git.Settings)
    {
        // "## <branch>[...<upstream> ...]" first, then "XY <path>" each, with the old path after a rename or a copy
        // (R or C in either column: staged, or in the working tree after git add -N).
        let arguments = ["status", "--porcelain=v1", "-z", "-b", "--untracked-files=all", submoduleHeads]
        let settings = Git.ownSettings(in: root)
        var entries = (Git.run(arguments, in: root, settings) ?? "").split(separator: "\0")[...]
        var branch: String?
        var unborn = false
        if let first = entries.first, first.hasPrefix("## ") {
            entries = entries.dropFirst()
            let head = first.dropFirst(3)
            let unbornPrefix = "No commits yet on "
            if head.hasPrefix(unbornPrefix) {
                unborn = true
                branch = String(head.dropFirst(unbornPrefix.count))
            } else if head != "HEAD (no branch)" {
                branch = String(head.range(of: "...").map { head[..<$0.lowerBound] } ?? head)
            }
        }
        var files: [ChangedFile] = []
        while let entry = entries.popFirst() {
            let code = entry.prefix(2)
            var path = String(entry.dropFirst(3))
            let from = code.contains("R") || code.contains("C") ? entries.popFirst().map(String.init) : nil
            // Added, moved or copied, then deleted from the working tree: what differs from HEAD is only a moved file's
            // old path, as git diff HEAD has it.
            if code.last == "D", "ARC".contains(code.first ?? " ") {
                guard code.first == "R", let from else { continue }
                path = from
            }
            let untracked = code == "??"
            let submodule = untracked ? nil : submodules.first(where: { $0.path == path })
            // As git does with ignore = all by itself: another commit is listed only once it is staged.
            if submodule?.ignored == "all", code.first == " " { continue }
            files.append(ChangedFile(path: path, isNew: untracked || unborn,
                                     isRepository: untracked ? path.hasSuffix("/") : submodule != nil))
        }
        // The submodules' own files are read with the settings of each, which git would not do.
        for submodule in submodules where !["dirty", "all"].contains(submodule.ignored)
            && !files.contains(where: { [submodule.path, submodule.path + "/"].contains($0.path) }) {
            let inside = status(in: (root as NSString).appendingPathComponent(submodule.path), submodules: []).files
            if inside.contains(where: { !$0.isNew || submodule.ignored != "untracked" }) {
                files.append(ChangedFile(path: submodule.path, isNew: false, isRepository: true))
            }
        }
        return (branch, files, settings)
    }

    /// Has git tell only which submodules are at another commit, not which have changed files.
    private static let submoduleHeads = "--ignore-submodules=dirty"

    /// The submodules of the repository at root that are checked out, as .gitmodules names them.
    static func submodules(in root: String) -> [GitSubmodule] {
        let modules = (root as NSString).appendingPathComponent(".gitmodules")
        guard FileManager.default.fileExists(atPath: modules) else { return [] }
        // Each "submodule.<name>.path\n<path>", and the same with ignore, ended by a NUL.
        func values(_ source: [String], _ keys: String) -> [Substring: String] {
            var values: [Substring: String] = [:]
            for entry in (Git.run(["config"] + source + ["-z", "--get-regexp", keys], in: root) ?? "").split(separator: "\0") {
                guard let end = entry.firstIndex(of: "\n") else { continue }
                values[entry[..<end]] = String(entry[entry.index(after: end)...])
            }
            return values
        }
        let pathKey = ".path", ignoreKey = ".ignore", everyIgnoreKey: Substring = "diff.ignoresubmodules"
        let named = values(["--file", modules], #"\.(path|ignore)$"#)
        // Config goes over .gitmodules, and what it says of every submodule is for those neither names.
        let config = values([], #"^(submodule\..*\.ignore|diff\.ignoresubmodules)$"#)
        return named.filter { $0.key.hasSuffix(pathKey) }
            .map { key, path in
                let ignore: Substring = key.dropLast(pathKey.count) + ignoreKey
                return GitSubmodule(path: path, ignored: config[ignore] ?? named[ignore] ?? config[everyIgnoreKey])
            }
            .filter { FileManager.default.fileExists(atPath: (root as NSString).appendingPathComponent($0.path + "/.git")) }
            .sorted { $0.path < $1.path }
    }

    /// The repositories directly in a folder that is not one, by name.
    private static func repositoriesInside(_ directory: String) -> [GitRepository] {
        let files = FileManager.default
        return ((try? files.contentsOfDirectory(atPath: directory)) ?? []).sorted()
            .filter { files.fileExists(atPath: (directory as NSString).appendingPathComponent($0 + "/.git")) }
            .map { GitRepository(path: (directory as NSString).appendingPathComponent($0), name: $0, kind: .inside) }
    }

    /// The branch, or nil outside a git repository or on a detached HEAD (where git prints nothing). A repository with
    /// no commit yet still has its branch.
    static func branch(in directory: String) -> String? {
        (Git.run(["branch", "--show-current"], in: directory)?.trimmingCharacters(in: .whitespacesAndNewlines))
            .flatMap { $0.isEmpty ? nil : $0 }
    }
}
