import AppKit

/// Settings > Colors.
extension SettingsWindow {
    private static let sliderWidth: CGFloat = 160
    private static let wellSize = NSSize(width: 44, height: 24)
    private static let paletteColumns = 8
    private static let paletteWellHeight: CGFloat = 22

    func makeColors() -> NSView {
        colorMode.target = self
        colorMode.action = #selector(colorModeChanged(_:))
        for well in [foregroundWell, backgroundWell] + paletteWells {
            well.target = self
            well.action = #selector(colorChanged(_:))
            well.isContinuous = false
        }
        for well in [foregroundWell, backgroundWell] {
            well.widthAnchor.constraint(equalToConstant: Self.wellSize.width).isActive = true
            well.heightAnchor.constraint(equalToConstant: Self.wellSize.height).isActive = true
        }
        for control in [opacity, gradient] {
            control.slider.target = self
            control.slider.action = #selector(fractionChanged(_:))
            control.slider.isContinuous = false
            control.slider.widthAnchor.constraint(equalToConstant: Self.sliderWidth).isActive = true
            control.label.font = .monospacedDigitSystemFont(ofSize: Chrome.text, weight: .regular)
            control.label.alignment = .right
            control.label.widthAnchor.constraint(equalToConstant: Self.numberWidth).isActive = true
        }

        // Rows of paletteColumns columns of one width, each as wide as the row allows (the mockup's grid).
        let swatchRow = NSStackView(views: stride(from: 0, to: paletteWells.count, by: Self.paletteColumns).map { start in
            let wells = paletteWells[start..<min(start + Self.paletteColumns, paletteWells.count)]
            let row = NSStackView(views: wells.enumerated().map { offset, well in
                well.heightAnchor.constraint(equalToConstant: Self.paletteWellHeight).isActive = true
                let number = Chrome.label("\(start + offset)", size: Chrome.smallText, mono: true, color: .secondaryLabelColor)
                let entry = NSStackView(views: [well, number])
                entry.orientation = .vertical
                entry.spacing = Self.groupPartSpacing / 2
                well.widthAnchor.constraint(equalTo: entry.widthAnchor).isActive = true
                return entry as NSView
            })
            row.distribution = .fillEqually
            row.spacing = Self.spacing
            return row
        })
        swatchRow.orientation = .vertical
        swatchRow.spacing = Self.spacing
        swatchRow.edgeInsets = Self.rowPadding
        for row in swatchRow.arrangedSubviews {
            row.widthAnchor.constraint(equalTo: swatchRow.widthAnchor,
                                       constant: -Self.rowPadding.left - Self.rowPadding.right).isActive = true
        }

        return makePage(.colors, [
            Self.group(nil, [
                Self.row(String(localized: "Colors"), [colorMode]),
                Self.row(String(localized: "Text"), detail: String(localized: "Used when you choose the colors."), [foregroundWell]),
                Self.row(String(localized: "Background"), [backgroundWell]),
                Self.row(String(localized: "Gradient"), detail: String(localized: "Shows while the background is see-through. At the left end, one plain color."),
                         [gradient.slider, gradient.label]),
                Self.row(String(localized: "Background Opacity"), detail: String(localized: "Lower lets the desktop show through. At the right end, no gradient. Text stays as it is."),
                         [opacity.slider, opacity.label]),
            ]),
            Self.group(String(localized: "Palette"), [swatchRow],
                       note: String(localized: "Click a color to change it. Colors 16 to 255 can be set with palette in the config file.")),
        ])
    }

    /// The settings of this page, as the file has them, but for the colors themselves (showColors).
    func showColorSettings() {
        colorMode.selectedSegment = config.customColors ? 1 : 0
        for well in [foregroundWell, backgroundWell] { well.isEnabled = config.customColors }
        for (control, value) in [(opacity, config.backgroundOpacity), (gradient, config.backgroundGradient)] {
            control.slider.doubleValue = value
            control.label.stringValue = value.formatted(.percent.precision(.fractionLength(0)))
        }
        // At full opacity the ground is the plain color, so the gradient's slider has nothing to set.
        for control in [gradient.slider, gradient.label] as [NSControl] { control.isEnabled = config.gradientShown }
    }

    /// The colors for light or dark mode, whichever the window is in, in the wells and the preview.
    func showColors() {
        if let colors = config.colors(dark: window?.effectiveAppearance.isDark ?? false) {
            foregroundWell.color = NSColor(rgb: colors.foreground)
            backgroundWell.color = NSColor(rgb: colors.background)
            for (well, rgb) in zip(paletteWells, colors.palette) { well.color = NSColor(rgb: rgb) }
        }
        showPreview()
    }

    /// Following light and dark mode takes the foreground and background out of the file; choosing writes the ones
    /// shown now, to change from there.
    @objc private func colorModeChanged(_ sender: NSSegmentedControl) {
        let choose = sender.selectedSegment == 1
        save("foreground", choose ? [foregroundWell.color.configValue] : [], nil)
        save("background", choose ? [backgroundWell.color.configValue] : [], nil)
    }

    @objc private func colorChanged(_ sender: NSColorWell) {
        if sender === foregroundWell {
            save("foreground", [sender.color.configValue], nil)
        } else if sender === backgroundWell {
            save("background", [sender.color.configValue], nil)
        } else if let entry = paletteWells.firstIndex(of: sender) {
            save("palette", ["\(entry)=\(sender.color.configValue)"], entry)
        }
    }

    @objc private func fractionChanged(_ sender: NSSlider) {
        save(sender === opacity.slider ? "background-opacity" : "background-gradient", [String(format: "%g", sender.doubleValue)], nil)
    }
}
