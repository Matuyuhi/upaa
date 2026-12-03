#!/bin/sh
# Where macOS and other apps find upaa as a terminal (#252), as Launch Services reads the built app's Info.plist: a shell
# for programs and shell scripts (what apps ask for when they list terminals), and an app that opens folders, without
# taking either over from Terminal and Finder. Run by scripts/test.sh from the repository's root, after the build.
set -eu

app="$PWD/build/upaa.app"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
dir="$(mktemp -d "${TMPDIR:-/tmp}/upaa-ls.XXXXXX")"
# The checkout's build stays out of Open With once checked.
trap '"$lsregister" -u "$app"; rm -rf "$dir"' EXIT
"$lsregister" -f "$app"

cat > "$dir/check.swift" << 'SWIFT'
import AppKit
import CoreServices

let app = URL(fileURLWithPath: CommandLine.arguments[1])
let id = Bundle(url: app)!.bundleIdentifier!
var failed = false

func check(_ passed: Bool, _ what: String) {
    print((passed ? "ok: " : "FAILED: ") + what)
    if !passed { failed = true }
}

func handlers(_ type: String, _ role: LSRolesMask) -> [String] {
    LSCopyAllRoleHandlersForContentType(type as CFString, role)?.takeRetainedValue() as? [String] ?? []
}

func defaultHandler(_ type: String) -> String? {
    LSCopyDefaultRoleHandlerForContentType(type as CFString, .all)?.takeRetainedValue() as String?
}

for type in ["public.unix-executable", "com.apple.terminal.shell-script", "public.shell-script"] {
    check(handlers(type, .shell).contains(id), "\(id) is a shell for \(type)")
}
// Terminal and Finder own these; upaa is only offered beside them.
for type in ["public.unix-executable", "com.apple.terminal.shell-script", "public.folder"] {
    check(defaultHandler(type) != id, "\(id) is not the default for \(type) (\(defaultHandler(type) ?? "none"))")
}
let folders = NSWorkspace.shared.urlsForApplications(toOpen: URL(fileURLWithPath: NSTemporaryDirectory()))
check(folders.contains { Bundle(url: $0)?.bundleIdentifier == id }, "\(id) opens folders")
exit(failed ? 1 : 0)
SWIFT

swift "$dir/check.swift" "$app"
