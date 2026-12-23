import Foundation

/// git, as the Changes panel runs it: every few seconds, only to read. What it runs and shows comes from git itself and
/// the user's own config, not from the repository's: no hooks, no other diff programs and no signature checks, and a
/// file monitor or a filter only as the user set it. It takes no locks from a git the user runs, and stays off the
/// network.
enum Git {
    /// Config for one run of git, over every file's.
    typealias Settings = [(key: String, value: String)]

    private static let always: Settings = [("core.hooksPath", "/dev/null"), ("log.showSignature", "false")]
    /// A path is only that file, whatever characters are in its name. git takes no other way to read paths with it.
    private static let environment = [
        "GIT_OPTIONAL_LOCKS": "0", "GIT_ALLOW_PROTOCOL": "", "GIT_LITERAL_PATHSPECS": "1",
        "GIT_GLOB_PATHSPECS": "0", "GIT_ICASE_PATHSPECS": "0", "GIT_NOGLOB_PATHSPECS": "0",
    ]
    /// git takes a run's config from its environment too, where a key may hold any character: how many there are, then
    /// each key and value by number.
    private static let settingCount = "GIT_CONFIG_COUNT", settingKey = "GIT_CONFIG_KEY_", settingValue = "GIT_CONFIG_VALUE_"
    /// For diff and show.
    static let ownDiff = ["--no-ext-diff", "--no-textconv"]

    /// The settings that name what git runs as it compares files.
    private static let runs = #"^(core\.fsmonitor|filter\..*\.(clean|process|required)|lfs\.extension\..*\.clean)$"#
    /// The scopes, as git names them, of a repository's own config.
    private static let repositoryScopes: Set<Substring> = ["local", "worktree"]

    /// Output of git, or nil if it failed. diff --no-index exits with 1 when the files differ, which is not a failure.
    static func run(_ arguments: [String], in directory: String, _ settings: Settings = []) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", directory] + arguments
        var variables = ProcessInfo.processInfo.environment.merging(environment) { $1 }
        // After those upaa itself was started with, so that these win.
        var count = variables[settingCount].flatMap(Int.init) ?? 0
        for setting in always + settings {
            variables[settingKey + String(count)] = setting.key
            variables[settingValue + String(count)] = setting.value
            count += 1
        }
        variables[settingCount] = String(count)
        process.environment = variables
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return process.terminationStatus <= 1 ? String(decoding: data, as: UTF8.self) : nil
    }

    /// What puts back the user's own value, or none, for each of runs that the repository sets, for the commands that
    /// read its files (status, diff).
    static func ownSettings(in repository: String) -> Settings {
        // A scope, then "key\nvalue" (or the key alone), each ended by a NUL. The files come from the widest scope to
        // the repository's.
        let fields = (run(["config", "--show-scope", "-z", "--get-regexp", runs], in: repository) ?? "").split(separator: "\0")
        var own: [String: String] = [:]
        var replaced: Set<String> = []
        for index in stride(from: 1, to: fields.count, by: 2) {
            let parts = fields[index].split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            if repositoryScopes.contains(fields[index - 1]) {
                replaced.insert(parts[0])
            } else {
                // A key alone is on, to git.
                own[parts[0]] = parts.count > 1 ? parts[1] : "true"
            }
        }
        return replaced.sorted().map { ($0, own[$0] ?? "") }
    }
}
