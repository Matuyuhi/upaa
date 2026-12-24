// TEMPORARY: what another process sees on the clipboard.
import AppKit
let board = NSPasteboard.general
let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
print("count=\(board.changeCount) urls=\(urls.map(\.path)) types=\(board.types?.map(\.rawValue) ?? [])")
