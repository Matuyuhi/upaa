import AppKit

/// Settings > Font.
extension SettingsWindow {
    private static let previewPadding: CGFloat = 12
    /// The preview's sample: a prompt, then Japanese beside Latin letters that look alike, to see their widths.
    private static let previewText = "~/upaa ❯ zig build -Doptimize=ReleaseFast\n日本語 と English 0O 1lI {}[]"
    private static let fontWidth: CGFloat = 220

    func makeFont() -> NSView {
        // Monospaced families for the font, each shown in its own face. Any family can be a fallback, such as a
        // Nerd Font with only icons.
        let manager = NSFontManager.shared
        let monospaced = Set((manager.availableFontNames(with: .fixedPitchFontMask) ?? []).compactMap {
            NSFont(name: $0, size: NSFont.systemFontSize)?.familyName
        })
        for family in monospaced.sorted(by: { $0.localizedStandardCompare($1) == .orderedAscending }) {
            fontButton.addItem(withTitle: family)
            if let font = manager.font(withFamily: family, traits: [], weight: Self.regularWeight, size: NSFont.systemFontSize) {
                fontButton.lastItem?.attributedTitle = NSAttributedString(string: family, attributes: [.font: font])
            }
        }
        fontButton.target = self
        fontButton.action = #selector(familiesChanged(_:))
        fontButton.widthAnchor.constraint(equalToConstant: Self.fontWidth).isActive = true
        Self.number(sizeField, sizeStepper, range: Config.fontSizes, fractions: true)
        for control in [sizeField, sizeStepper] as [NSControl] {
            control.target = self
            control.action = #selector(sizeChanged(_:))
        }

        previewBox.addSubview(preview)
        preview.pin(to: previewBox, inset: Self.previewPadding)
        preview.stringValue = Self.previewText

        let add = NSButton(title: String(localized: "Add"), image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil)!,
                           target: self, action: #selector(addFallback(_:)))
        add.imagePosition = .imageLeading
        add.controlSize = .small

        return makePage(.font, [
            previewBox,
            Self.group(nil, [
                Self.row(String(localized: "Font"), detail: String(localized: "A monospaced font on this Mac."), [fontButton]),
                Self.row(String(localized: "Size"), detail: String(localized: "Cmd-+ and Cmd-− change it too; Cmd-0 comes back to this size."),
                         [sizeField, sizeStepper, NSTextField(labelWithString: String(localized: "pt"))]),
            ]),
            Self.group(String(localized: "Fallbacks"), [fallbacks, Self.row("", [add])],
                       note: String(localized: """
                           Characters the font lacks (such as Nerd Font icons) are drawn with the first fallback that has \
                           them, from the top. Drag a fallback by its handle to move it.
                           """)),
        ])
    }

    /// The font, its size and its fallbacks, as the file has them.
    func showFont() {
        Self.select(config.fontFamilies.first, in: fontButton)
        sizeField.doubleValue = config.fontSize
        sizeStepper.doubleValue = config.fontSize
        fallbacks.arrangedSubviews.forEach { $0.removeFromSuperview() }
        config.fontFamilies.dropFirst().forEach(addFallbackRow)
    }

    /// The preview in the chosen font and size, in the terminal's colors.
    func showPreview() {
        let manager = NSFontManager.shared
        let size = sizeField.doubleValue
        preview.font = fontButton.titleOfSelectedItem
            .flatMap { manager.font(withFamily: $0, traits: [], weight: Self.regularWeight, size: size) }
            ?? .monospacedSystemFont(ofSize: size, weight: .regular)
        guard let colors = config.colors(dark: window?.effectiveAppearance.isDark ?? false) else { return }
        preview.textColor = NSColor(rgb: colors.foreground)
        previewBox.color = NSColor(rgb: colors.background)
    }

    private func addFallbackRow(_ family: String) {
        let grip = FallbackGrip(image: NSImage(systemSymbolName: "line.3.horizontal", accessibilityDescription: String(localized: "Move"))!)
        grip.contentTintColor = .tertiaryLabelColor
        grip.onDrop = { [weak self] in self?.familiesChanged(nil) }
        let button = FontPicker()
        button.addItems(withTitles: families)
        Self.select(family, in: button)
        button.target = self
        button.action = #selector(familiesChanged(_:))
        button.widthAnchor.constraint(equalToConstant: Self.fontWidth).isActive = true
        let remove = NSButton(image: NSImage(systemSymbolName: "minus.circle", accessibilityDescription: String(localized: "Remove"))!,
                              target: self, action: #selector(removeFallback(_:)))
        remove.isBordered = false
        let row = NSStackView(views: [grip, Chrome.spacer(), button, remove])
        row.spacing = Self.spacing
        row.edgeInsets = Self.rowPadding
        row.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.rowMinHeight).isActive = true
        fallbacks.addArrangedSubview(row)
        row.widthAnchor.constraint(equalTo: fallbacks.widthAnchor).isActive = true
    }

    /// Selects family, adding it if the list lacks it (a name the file gives that is not a family name, or a font
    /// that is not installed), so that what the file says is kept.
    private static func select(_ family: String?, in button: NSPopUpButton) {
        guard let family else { return }
        if button.item(withTitle: family) == nil { button.addItem(withTitle: family) }
        button.selectItem(withTitle: family)
    }

    /// A new fallback starts as the first Nerd Font installed, the usual reason to add one.
    @objc private func addFallback(_ sender: Any?) {
        addFallbackRow(families.first { $0.localizedCaseInsensitiveContains("Nerd Font") } ?? families.first ?? "")
        familiesChanged(nil)
    }

    @objc private func removeFallback(_ sender: NSButton) {
        sender.superview?.removeFromSuperview()
        familiesChanged(nil)
    }

    /// The font, then its fallbacks from the top, one font-family line each.
    @objc private func familiesChanged(_ sender: Any?) {
        guard let font = fontButton.titleOfSelectedItem else { return }
        let chosen = fallbacks.arrangedSubviews.compactMap { $0.subviews.compactMap { $0 as? NSPopUpButton }.first?.titleOfSelectedItem }
        save("font-family", ([font] + chosen).map { "\"\($0)\"" }, nil)
        showPreview()
    }

    @objc private func sizeChanged(_ sender: NSControl) {
        if sender === sizeStepper { sizeField.doubleValue = sizeStepper.doubleValue } else { sizeStepper.doubleValue = sizeField.doubleValue }
        save("font-size", [String(format: "%g", sizeField.doubleValue)], nil)
        showPreview()
    }
}
