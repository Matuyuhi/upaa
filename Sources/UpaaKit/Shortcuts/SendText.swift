import AppIntents

/// Types the text into the tab, as the upaa command's send does, once the tab allows it.
struct SendText: AppIntent {
    static var title: LocalizedStringResource = "Send Text to Tab"
    static var description = IntentDescription("Types text into a tab of upaa, if the tab allows it.")

    @Parameter(title: "Text") var text: String
    @Parameter(title: "Tab") var tab: PaneEntity
    @Parameter(title: "Press Return", default: true) var enter: Bool

    @MainActor
    func perform() async throws -> some IntentResult {
        let typed = enter ? text + TabbedWindow.enter : text
        let pane = try await tab.allowed(String(localized: "Allow typing into this pane?"), TypedText.start(of: typed))
        if enter {
            guard await pane.session.submit(text, while: { tab.pane != nil }) else { throw ShortcutError.closed }
        } else {
            pane.session.write(text)
        }
        return .result()
    }
}
