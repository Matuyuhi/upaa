import XCTest
@testable import UpaaKit

/// TEMPORARY (#397): when the settings page's width is off by the scroll bar's.
@MainActor
final class ProbeTests: XCTestCase {
    private func views<View: NSView>(_ type: View.Type, in view: NSView) -> [View] {
        view.isHidden ? [] : ((view as? View).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) }
    }

    func testProbe() throws {
        print("PROBE preferred style \(NSScroller.preferredScrollerStyle == .legacy ? "legacy" : "overlay")")
        let problem = String(repeating: "a line that could not be read, ", count: 8)
        for style in ["preferred", "legacy", "overlay"] {
            for shown in [false, true] {
                var once = 0, twice = 0, cycle = 0, overrun = 0
                var first = ""
                let rounds = 12
                for _ in 0..<rounds {
                    // A new window each time, as the first page of the first size is where it was off.
                    for mode in 0..<3 {
                        let settings = SettingsWindow(config: Config(text: "font-family = Menlo\n"), problems: [("mascot", problem)]) { _, _, _ in }
                        let window = try XCTUnwrap(settings.window)
                        let content = try XCTUnwrap(window.contentView)
                        let sidebar = try XCTUnwrap(views(NSTableView.self, in: content).first)
                        let scroll = try XCTUnwrap(views(NSScrollView.self, in: content).first { $0.documentView !== sidebar })
                        if style != "preferred" { scroll.scrollerStyle = style == "legacy" ? .legacy : .overlay }
                        if shown { window.orderFront(nil) }
                        window.setContentSize(SettingsWindow.size)
                        sidebar.selectRowIndexes([0], byExtendingSelection: false)
                        func off() -> CGFloat { (scroll.documentView?.frame.width ?? 0) - scroll.contentView.bounds.width }
                        switch mode {
                        case 0:
                            window.layoutIfNeeded()
                            if abs(off()) > 1 {
                                once += 1
                                first = "page \(scroll.documentView!.frame.width) clip \(scroll.contentView.bounds.width) needsLayout page \(scroll.documentView!.needsLayout) clip \(scroll.contentView.needsLayout) scroll \(scroll.needsLayout) content \(content.needsLayout) scrollerHidden \(scroll.verticalScroller?.isHidden ?? true)"
                            }
                        case 1:
                            window.layoutIfNeeded()
                            window.layoutIfNeeded()
                            if abs(off()) > 1 { twice += 1 }
                        default:
                            // Nothing asked for: what the app gets from AppKit's own display cycle.
                            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
                            if abs(off()) > 1 { cycle += 1 }
                            if let page = scroll.documentView {
                                overrun += views(NSControl.self, in: page).filter { page.convert($0.bounds, from: $0).maxX > scroll.contentView.bounds.width + 1 }.count
                            }
                        }
                        window.orderOut(nil)
                    }
                }
                print("PROBE style \(style) shown \(shown): off of \(rounds): layout once \(once), twice \(twice), display cycle \(cycle), controls past the edge \(overrun) \(first)")
            }
        }
    }
}
