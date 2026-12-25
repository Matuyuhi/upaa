import Foundation

extension URL {
    /// Whether a file link (file://) is for a file of this Mac: it names no computer, or this one.
    var isOnThisMac: Bool {
        let host = host?.lowercased() ?? ""
        return host.isEmpty || host == "localhost" || Self.firstLabel(host) == Self.firstLabel(Self.thisMac)
    }

    /// The Mac's name as programs write it in a file link (ls --hyperlink takes gethostname's), which needs no network,
    /// unlike ProcessInfo.hostName.
    private static var thisMac: String {
        var name = [CChar](repeating: 0, count: Int(MAXHOSTNAMELEN) + 1)
        return gethostname(&name, name.count - 1) == 0 ? String(cString: name).lowercased() : ""
    }

    /// A host name up to its first dot, so that the Mac's name matches whatever domain the network adds to it.
    private static func firstLabel(_ host: String) -> Substring {
        host.prefix { $0 != "." }
    }
}
