import AppIntents

/// The text on the tab's screen, as the upaa command's read gives it, once the tab allows it.
struct ReadScreen: AppIntent {
    static var title: LocalizedStringResource = "Read Tab’s Screen"
    static var description = IntentDescription("Gives the text on a tab’s screen in upaa, if the tab allows it.")

    @Parameter(title: "Tab") var tab: PaneEntity

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> {
        let pane = try await tab.allowed(String(localized: "Allow reading this pane’s screen?"))
        return .result(value: pane.session.plainText())
    }
}
