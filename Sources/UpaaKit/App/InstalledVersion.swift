import CUpaaCore
import Foundation

/// The version of this copy of upaa on the disk, which can be newer than the one that runs: `upaa update` in a terminal
/// replaces the app and leaves it running (#605).
final class InstalledVersion {
    private let source: DispatchSourceFileSystemObject?

    /// changed gets, on the main thread, the tag of the version at app when it is newer than the one that runs, or else
    /// nil: now, and each time something is put into the app's folder or taken out of it, as install.sh does.
    init(of app: URL, changed: @escaping (String?) -> Void) {
        // The folder, since the app in it is not changed but replaced.
        let descriptor = open(app.deletingLastPathComponent().path, O_EVTONLY)
        source = descriptor < 0 ? nil : DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source?.setEventHandler { changed(Self.newer(at: app)) }
        source?.setCancelHandler { close(descriptor) }
        source?.resume()
        changed(Self.newer(at: app))
    }

    deinit {
        source?.cancel()
    }

    /// Read from the file, as Bundle keeps what it read at launch. scripts/build-app.sh puts the version there.
    static func newer(at app: URL) -> String? {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard let version = info?["CFBundleShortVersionString"] as? String, upaa_version_is_newer(version)
        else { return nil }
        return "v" + version
    }
}
