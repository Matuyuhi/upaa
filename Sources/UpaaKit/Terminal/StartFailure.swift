import CUpaaCore
import Darwin
import Foundation

/// Why a pane could not open, in words for the sheet that says so (AppDelegate.say) and the upaa command's answer (#586).
enum StartFailure: Error {
    /// As many terminals are open, in all apps together, as macOS allows.
    case noTerminals
    /// upaa has as many files open as macOS lets it.
    case tooManyFiles
    case other

    /// What could not be done, before the reason.
    static let newTab = String(localized: "Could not open a new tab")
    static let split = String(localized: "Could not split the pane")
    static let newWindow = String(localized: "Could not open a new window")
    static let reopen = String(localized: "Could not reopen a tab")
    static let reopenWindow = String(localized: "Could not reopen a window")

    /// How many terminals macOS allows, in all apps together.
    static var mostTerminals: Int {
        var most: Int32 = 0
        var size = MemoryLayout.size(ofValue: most)
        sysctlbyname("kern.tty.ptmx_max", &most, &size, nil, 0)
        return Int(most)
    }

    /// failure is one of UPAA_START_*.
    init(_ failure: UInt8) {
        switch Int(failure) {
        case UPAA_START_NO_TERMINALS: self = .noTerminals
        case UPAA_START_TOO_MANY_FILES: self = .tooManyFiles
        default: self = .other
        }
    }

    /// own is how many panes upaa has, which tells whether another app has most of them.
    func reason(own: Int, most: Int) -> String {
        switch self {
        case .noTerminals:
            String(localized: """
                This Mac has no terminals left: \(most) can be open at once, and upaa has \(own) of them. \
                Close tabs that you do not use, or quit other apps that use terminals, then try again.
                """)
        case .tooManyFiles:
            String(localized: "upaa has as many files open as it can. Close tabs that you do not use, then try again.")
        case .other:
            String(localized: "Could not start a shell.")
        }
    }
}
