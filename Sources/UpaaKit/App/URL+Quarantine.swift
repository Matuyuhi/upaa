import Foundation

extension URL {
    private static let quarantine = "com.apple.quarantine"
    /// The flag for a download in the quarantine's first field, a hexadecimal number. A file saved by a sandboxed app, such
    /// as TextEdit, is quarantined too, without this flag.
    private static let downloadFlag: UInt = 0x1

    /// Whether the file came from the internet, as the app that saved it, such as a browser or Mail, marked it.
    var cameFromTheInternet: Bool {
        let size = getxattr(path, Self.quarantine, nil, 0, 0, 0)
        guard size > 0 else { return false }
        var mark = [UInt8](repeating: 0, count: size)
        guard getxattr(path, Self.quarantine, &mark, size, 0, 0) == size else { return false }
        return Self.isDownload(quarantine: String(decoding: mark, as: UTF8.self))
    }

    static func isDownload(quarantine mark: String) -> Bool {
        (UInt(mark.prefix { $0 != ";" }, radix: 16) ?? 0) & downloadFlag != 0
    }
}
