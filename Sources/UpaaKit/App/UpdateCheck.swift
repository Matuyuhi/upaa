import Foundation
import CUpaaCore

/// Checks whether a newer version is published on GitHub Releases, and installs it when asked to.
///
/// Queries GitHub when started (at launch, or when the check is turned on) and every hour after that while upaa runs,
/// and each time About upaa opens.
/// Setting the environment variable UPAA_NO_UPDATE_CHECK makes this do nothing.
enum UpdateCheck {
    private static let latestReleaseURL = URL(string: "https://api.github.com/repos/Matuyuhi/upaa/releases/latest")!
    /// How long after a query the next one is made while upaa runs.
    private static let interval: TimeInterval = 60 * 60
    /// How long the query may take before it is given up until the next one.
    private static let timeout: TimeInterval = 5
    private static let latestTagKey = "updateCheck.latestTag"

    /// How often the shell that opens upaa again looks whether this process has quit.
    private static let relaunchPoll: TimeInterval = 0.2
    /// The app's name, as install.sh names it.
    private static let appName = "upaa.app"

    /// The command that installs the latest release (scripts/upaa-launcher.sh).
    static let command = "upaa update"

    /// Whether this copy can install a release in its own place: one named as install.sh names it, and not the one that
    /// scripts/build-app.sh builds in a checkout, which a release would replace.
    static var canInstall: Bool {
        let app = Bundle.main.bundleURL
        let checkout = app.deletingLastPathComponent().deletingLastPathComponent()
        return app.lastPathComponent == appName
            && !FileManager.default.fileExists(atPath: checkout.appendingPathComponent("build.zig.zon").path)
    }

    /// Repeats the query until stop.
    private(set) static var timer: Timer?

    /// The tag that this upaa has from start or fetch. The one in the defaults is also that of another upaa that runs, so
    /// it does not say whether this one has told of it (#614).
    private static var told: String?

    /// Whether the check may ask GitHub at all.
    static var enabled: Bool { ProcessInfo.processInfo.environment["UPAA_NO_UPDATE_CHECK"] == nil }

    /// Passes to notify, on the main thread, the tag of a newer version: the one the previous query found, then each
    /// newer one that a query finds, now and every interval until stop.
    static func start(notify: @escaping (String) -> Void) {
        guard enabled else { return }
        told = UserDefaults.standard.string(forKey: latestTagKey)
        if let told, upaa_version_is_newer(told) { notify(told) }
        query(notify: notify)
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in query(notify: notify) }
    }

    static func stop() {
        timer?.invalidate()
        timer = nil
    }

    private static func query(notify: @escaping (String) -> Void) {
        fetch { tag, isNew in
            // A query still out when stop was called tells nothing, since the check is off.
            guard let tag, isNew, timer != nil else { return }
            notify(tag)
        }
    }

    /// Asks GitHub for the latest release and keeps its tag, also while the timer is stopped (About upaa asks this way).
    /// done gets, on the main thread, that tag (nil when the query failed) and whether it is a newer version that this
    /// upaa has not told of yet: one it has is not shown again, so Later keeps it away.
    static func fetch(done: @escaping (_ tag: String?, _ isNew: Bool) -> Void) {
        let defaults = UserDefaults.standard
        var request = URLRequest(url: latestReleaseURL, timeoutInterval: timeout)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        URLSession.shared.dataTask(with: request) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data,
                  let release = try? JSONDecoder().decode(Release.self, from: data)
            else { return DispatchQueue.main.async { done(nil, false) } }
            let tag = release.tag_name
            defaults.set(tag, forKey: latestTagKey)
            DispatchQueue.main.async {
                let isNew = tag != told && upaa_version_is_newer(tag)
                told = tag
                done(tag, isNew)
            }
        }.resume()
    }

    /// Installs the release tag where this app is, with that release's own install.sh (`upaa update <tag>`,
    /// scripts/upaa-launcher.sh). done gets, on the main thread, nil once it is installed, or else why it was not: the
    /// installer's last line.
    static func install(_ tag: String, done: @escaping (String?) -> Void) {
        let process = Process()
        process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/Resources/bin/upaa")
        process.arguments = ["update", tag]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        DispatchQueue.global().async {
            var failure: String?
            do {
                try process.run()
                let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
                if process.terminationStatus != 0 {
                    failure = text.split(separator: "\n").last.map(String.init)
                        ?? String(localized: "The installer stopped without saying why.")
                }
            } catch {
                failure = error.localizedDescription
            }
            // done can ask before upaa quits or say what failed. Not kept waiting by an alert that shows already.
            DispatchQueue.main.async { RunLoop.offMainQueue(inModes: [.common]) { done(failure) } }
        }
    }

    /// Opens this app again once this process has quit, from a shell that outlives it. As a new one (-n), since open would
    /// only bring another upaa that runs to the front (#614).
    static func relaunch() {
        let shell = Process()
        shell.executableURL = URL(fileURLWithPath: "/bin/sh")
        shell.arguments = [
            "-c", "while kill -0 \"$1\" 2> /dev/null; do sleep \"$2\"; done; open -n \"$3\"", "sh",
            String(ProcessInfo.processInfo.processIdentifier), String(relaunchPoll), Bundle.main.bundlePath,
        ]
        try? shell.run()
    }

    private struct Release: Decodable {
        let tag_name: String
    }
}
