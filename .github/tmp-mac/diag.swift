import AppKit
print("combined", CGEventSource.flagsState(.combinedSessionState).rawValue, "hid", CGEventSource.flagsState(.hidSystemState).rawValue, "NSEvent", NSEvent.modifierFlags.rawValue)
print("zed app", NSWorkspace.shared.urlForApplication(withBundleIdentifier: "dev.zed.Zed")?.path ?? "none")
print("zed scheme", NSWorkspace.shared.urlForApplication(toOpen: URL(string: "zed://file/x")!)?.path ?? "none")
print("running", NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier).filter { !$0.hasPrefix("com.apple.") || $0.contains("Edit") })
print("pointer", CGEvent(source: nil)?.location ?? .zero, "front", NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none")
