import AppKit

extension ChangesPanel {
    /// A chip for each of the files, the selected one's in bold.
    func chips(_ files: [ChangedFile], selected: String?, root: String) -> NSView {
        func label(_ path: String) -> NSTextField {
            Chrome.label(path, size: Chrome.smallText, weight: path == selected ? .medium : .regular, mono: true,
                         color: path == selected ? .labelColor : .secondaryLabelColor)
        }
        // One label measures all but the selected one, as making one for each would take longer.
        let measuring = label("")
        let padding = Self.chip.padding
        let sizes = files.map { file in
            measuring.stringValue = file.path
            let text = (file.path == selected ? label(file.path) : measuring).intrinsicContentSize
            return NSSize(width: text.width + padding.left + padding.right,
                          height: text.height + padding.top + padding.bottom)
        }
        let isVoiceOverOn = { NSWorkspace.shared.isVoiceOverEnabled }
        return FlowView(sizes: sizes, isVoiceOverOn: isVoiceOverOn) { [weak self] index in
            let file = files[index]
            let chip = Clickable(cornerRadius: Self.chip.radius, selected: file.path == selected, [label(file.path)],
                                 padding: padding)
            // A repository inside has no diff here: a click shows it.
            let inside = (root as NSString)
                .appendingPathComponent(file.path.hasSuffix("/") ? String(file.path.dropLast()) : file.path)
            chip.onClick = file.isRepository ? { self?.show(repository: inside) } : { self?.select(file.path) }
            return chip
        }
    }
}
