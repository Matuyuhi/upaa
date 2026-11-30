import Foundation

/// How much of each AI coding tool's quota is used (#138), read the way the tools' own clients read it: Claude Code's
/// login in the Keychain, the codex CLI's app-server, and gh's login. None of these endpoints is public, so a tool
/// that cannot be read shows why instead. Nothing is written back: an expired token is left for the tool to refresh.
enum Usage {
    struct Limit {
        let name: String
        let usedPercent: Double
        let resets: Date?
    }

    struct Tool {
        let name: String
        var limits: [Limit] = []
        /// Why the limits could not be read, nil if they were.
        var problem: String?
    }

    /// The last read, shared by every window, so that more windows do not ask the services more often.
    private(set) static var tools: [Tool]?
    private static var readAt = Date.distantPast
    private static var reading = false
    /// How often the quotas are read while a window shows them.
    private static let interval: TimeInterval = 120
    /// How long a request or a tool may take before it is given up.
    private static let timeout: TimeInterval = 15

    /// Reads the quotas again in the background if the last read is older than the interval, then calls done on the
    /// main thread.
    static func read(done: @escaping () -> Void) {
        guard !reading, Date().timeIntervalSince(readAt) >= interval else { return }
        reading = true
        DispatchQueue.global(qos: .utility).async {
            let read = [claude(), codex(), copilot()]
            DispatchQueue.main.async {
                tools = read
                readAt = Date()
                reading = false
                done()
            }
        }
    }

    // MARK: The tools

    private static func claude() -> Tool {
        var tool = Tool(name: "Claude Code")
        guard let login = run("/usr/bin/security", ["find-generic-password", "-s", "Claude Code-credentials", "-w"]),
              let token = ((json(login) as? [String: Any])?["claudeAiOauth"] as? [String: Any])?["accessToken"] as? String
        else {
            tool.problem = String(localized: "Not signed in to Claude Code")
            return tool
        }
        let answer = get("https://api.anthropic.com/api/oauth/usage",
                         ["Authorization": "Bearer \(token)", "anthropic-beta": "oauth-2025-04-20"])
        guard let limits = (answer.json as? [String: Any])?["limits"] as? [[String: Any]] else {
            tool.problem = answer.problem
            return tool
        }
        for limit in limits {
            guard let percent = limit["percent"] as? Double else { continue }
            let name: String
            switch limit["kind"] as? String {
            case "session": name = String(localized: "5h")
            case "weekly_all": name = String(localized: "Week")
            case "weekly_scoped":
                let model = ((limit["scope"] as? [String: Any])?["model"] as? [String: Any])?["display_name"] as? String
                name = String(localized: "Week (\(model ?? "?"))")
            default: continue
            }
            tool.limits.append(Limit(name: name, usedPercent: percent,
                                     resets: (limit["resets_at"] as? String).flatMap(date(iso:))))
        }
        return tool
    }

    private static func codex() -> Tool {
        var tool = Tool(name: "Codex")
        // The app-server ignores a request sent before it answered initialize, so the two go one at a time.
        let messages = [
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"upaa","version":"1"}}}"#,
            #"{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read","params":{}}"#,
        ]
        let answer = run("codex", ["app-server"], messages: messages)?.split(separator: "\n")
            .first { $0.contains(#""id":2"#) }
        guard let answer, let limits = ((json(String(answer)) as? [String: Any])?["result"] as? [String: Any])?["rateLimits"]
            as? [String: Any]
        else {
            tool.problem = String(localized: "Could not read codex (is it installed and signed in?)")
            return tool
        }
        if let month = limits["individualLimit"] as? [String: Any], let left = month["remainingPercent"] as? Double {
            tool.limits.append(Limit(name: String(localized: "Month"), usedPercent: whole - left,
                                     resets: (month["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:))))
        }
        // Some plans have a short window and a weekly one instead. The names are the app-server's (RateLimitWindow in
        // codex-rs/app-server-protocol, v2), and resetsAt is in seconds since 1970, as individualLimit's is.
        for key in ["primary", "secondary"] {
            guard let window = limits[key] as? [String: Any], let used = window["usedPercent"] as? Double else { continue }
            let week = (window["windowDurationMins"] as? Double ?? 0) >= minutesInWeek
            tool.limits.append(Limit(name: week ? String(localized: "Week") : String(localized: "5h"), usedPercent: used,
                                     resets: (window["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:))))
        }
        return tool
    }

    /// All of a quota, in percent. Codex and Copilot give what is left, which is turned into what is used.
    private static let whole: Double = 100

    /// A window this long or longer is a week's.
    private static let minutesInWeek: Double = 7 * 24 * 60

    private static func copilot() -> Tool {
        var tool = Tool(name: "Copilot")
        guard let token = run("gh", ["auth", "token"])?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            tool.problem = String(localized: "Not signed in to gh (gh auth login)")
            return tool
        }
        let answer = get("https://api.github.com/copilot_internal/user", ["Authorization": "token \(token)"])
        guard let body = answer.json as? [String: Any],
              let premium = (body["quota_snapshots"] as? [String: Any])?["premium_interactions"] as? [String: Any]
        else {
            tool.problem = answer.problem
            return tool
        }
        if (premium["unlimited"] as? Bool) != true, let left = premium["percent_remaining"] as? Double {
            let day = DateFormatter()
            day.dateFormat = "yyyy-MM-dd"
            day.timeZone = TimeZone(identifier: "UTC")
            tool.limits.append(Limit(name: String(localized: "Premium"), usedPercent: whole - left,
                                     resets: (body["quota_reset_date"] as? String).flatMap(day.date(from:))))
        }
        return tool
    }

    // MARK: Reading

    private static let session = URLSession(configuration: .ephemeral)
    private static let httpOK = 200

    /// A GET's body as JSON, or why there is none.
    private static func get(_ address: String, _ headers: [String: String]) -> (json: Any?, problem: String) {
        var request = URLRequest(url: URL(string: address)!, timeoutInterval: timeout)
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        var result: (Any?, String) = (nil, String(localized: "No answer"))
        let done = DispatchSemaphore(value: 0)
        session.dataTask(with: request) { data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode
            if status == httpOK, let data {
                result = (try? JSONSerialization.jsonObject(with: data), String(localized: "Unrecognized answer"))
            } else {
                result = (nil, status.map { String(localized: "HTTP \($0)") } ?? error?.localizedDescription ?? result.1)
            }
            done.signal()
        }.resume()
        done.wait()
        return result
    }

    /// Where Homebrew and the tools' own installers put gh and codex, which an app opened from the Finder does not
    /// have on its PATH. Only these two are looked for there: the folders are the user's to write, so a system
    /// command is never run from them.
    private static let toolPaths = [NSHomeDirectory() + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]

    /// Runs a command and returns what it printed, nil if it failed or printed nothing. A command named without a
    /// path is looked for on toolPaths, then the PATH. With messages, each is written as a line once the answer to
    /// the one before (the line with its id) came.
    private static func run(_ command: String, _ arguments: [String], messages: [String] = []) -> String? {
        let process = Process()
        if command.hasPrefix("/") {
            process.executableURL = URL(fileURLWithPath: command)
            process.arguments = arguments
        } else {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = [command] + arguments
            // Empty and relative entries would make env look in the current directory.
            let inherited = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":").filter { $0.hasPrefix("/") }
            process.environment = ProcessInfo.processInfo.environment
                .merging(["PATH": (toolPaths + inherited.map(String.init)).joined(separator: ":")]) { $1 }
        }
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // A write after the command quit fails instead of sending SIGPIPE, which would quit upaa.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        guard (try? process.run()) != nil else { return nil }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if process.isRunning { process.terminate() } }
        var printed = Data()
        for (index, message) in messages.enumerated() {
            guard (try? input.fileHandleForWriting.write(contentsOf: Data((message + "\n").utf8))) != nil else { return nil }
            let id = #""id":\#(index + 1)"#
            // The last piece may be a line still being written.
            while !String(decoding: printed, as: UTF8.self).split(separator: "\n", omittingEmptySubsequences: false)
                .dropLast().contains(where: { $0.contains(id) })
            {
                let chunk = output.fileHandleForReading.availableData
                // The command quit, or was stopped for taking too long, without answering.
                guard !chunk.isEmpty else { return nil }
                printed.append(chunk)
            }
        }
        try? input.fileHandleForWriting.close()
        if messages.isEmpty {
            printed = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return nil }
        } else if process.isRunning {
            process.terminate()
        }
        return printed.isEmpty ? nil : String(decoding: printed, as: UTF8.self)
    }

    private static func json(_ text: String) -> Any? {
        try? JSONSerialization.jsonObject(with: Data(text.utf8))
    }

    /// An ISO 8601 time, with or without fractions of a second (Claude's have six digits, more than the formatter takes).
    private static func date(iso text: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        let whole = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return formatter.date(from: whole)
    }
}
