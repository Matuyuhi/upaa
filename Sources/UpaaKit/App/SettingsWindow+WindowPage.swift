import AppKit

/// Settings > Window.
extension SettingsWindow {
    func makeWindow() -> NSView {
        Self.number(widthField, widthStepper, range: Config.windowWidths)
        Self.number(heightField, heightStepper, range: Config.windowHeights)
        for control in [widthField, widthStepper, heightField, heightStepper] as [NSControl] {
            control.target = self
            control.action = #selector(windowSizeChanged(_:))
        }
        return makePage(.window, [
            Self.group(String(localized: "New Window Size"), [
                Self.row(String(localized: "Width"), [widthField, widthStepper, NSTextField(labelWithString: String(localized: "columns"))]),
                Self.row(String(localized: "Height"), [heightField, heightStepper, NSTextField(labelWithString: String(localized: "rows"))]),
            ], note: String(localized: "The size of windows opened from now on. Open windows keep theirs.")),
            Self.group(String(localized: "Tabs"), [
                Self.row(String(localized: "Group tabs by project"),
                         detail: String(localized: "When they are in two git repositories or more. The tab list has a heading for each."),
                         [featureSwitch("tabs-by-project")]),
            ]),
        ])
    }

    /// The size new windows open at, as the file has it.
    func showWindowSize() {
        widthField.integerValue = config.cols
        widthStepper.integerValue = config.cols
        heightField.integerValue = config.rows
        heightStepper.integerValue = config.rows
    }

    @objc private func windowSizeChanged(_ sender: NSControl) {
        let width = sender === widthField || sender === widthStepper
        let (field, stepper) = width ? (widthField, widthStepper) : (heightField, heightStepper)
        if sender === stepper { field.integerValue = stepper.integerValue } else { stepper.integerValue = field.integerValue }
        save(width ? "window-width" : "window-height", ["\(field.integerValue)"], nil)
    }
}
