import AppKit

/// Settings > Links.
extension SettingsWindow {
    /// The field a domain is typed into, in Add Domain's sheet.
    private static let domainFieldWidth: CGFloat = 260

    func makeLinks() -> NSView {
        let add = NSButton(title: String(localized: "Add Domain…"), image: NSImage(systemSymbolName: "plus", accessibilityDescription: nil)!,
                           target: self, action: #selector(addDomain(_:)))
        add.imagePosition = .imageLeading
        add.controlSize = .small
        stopTrusting.target = self
        stopTrusting.action = #selector(distrustAll(_:))
        stopTrusting.controlSize = .small
        return makePage(.links, [
            Self.group(String(localized: "Trusted Domains"), [trustedRows, Self.row("", [add])], note: String(localized: """
                Links to these domains and their subdomains (github.com covers gist.github.com) open without asking. \
                Each is a link-trusted-domain line in the config file.
                """)),
            Self.group(nil, [
                Self.row(String(localized: "Stop Trusting All"), detail: String(localized: "Links to any domain ask again before they open."),
                         [stopTrusting]),
            ]),
        ])
    }

    /// A row for each trusted domain.
    func showTrustedDomains() {
        trustedRows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (index, domain) in config.trustedDomains.enumerated() {
            let remove = NSButton(image: NSImage(systemSymbolName: "minus.circle", accessibilityDescription: String(localized: "Remove"))!,
                                  target: self, action: #selector(distrustDomain(_:)))
            remove.isBordered = false
            remove.tag = index
            let row = Self.row(domain, [remove])
            trustedRows.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: trustedRows.widthAnchor).isActive = true
        }
        stopTrusting.isEnabled = !config.trustedDomains.isEmpty
    }

    @objc private func distrustDomain(_ sender: NSButton) {
        let trusted = config.trustedDomains
        guard trusted.indices.contains(sender.tag) else { return }
        save(Config.trustedDomainKey, trusted.enumerated().filter { $0.offset != sender.tag }.map(\.element), nil)
    }

    /// Asks for a domain and trusts it, kept as a link to it would be (lowercase, without www. in front).
    @objc private func addDomain(_ sender: Any?) {
        guard let window else { return }
        let field = NSTextField(string: "")
        field.placeholderString = "example.com"
        field.setFrameSize(NSSize(width: Self.domainFieldWidth, height: field.fittingSize.height))
        let alert = NSAlert()
        alert.messageText = String(localized: "Add a Trusted Domain")
        alert.informativeText = String(localized: "Links to it and its subdomains will open without asking.")
        alert.accessoryView = field
        alert.addButton(withTitle: String(localized: "Add"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = NSButton.escapeKey
        alert.window.initialFirstResponder = field
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            let entry = field.stringValue.trimmingCharacters(in: .whitespaces)
            let host = config.check(entry.contains("://") ? entry : "https://" + entry).host
            guard !host.isEmpty else {
                let problem = NSAlert()
                problem.messageText = String(localized: "“\(entry)” is not a domain name.")
                // The question's sheet is still closing.
                DispatchQueue.main.async { problem.beginSheetModal(for: window) }
                return
            }
            if !config.trustedDomains.contains(host) { save(Config.trustedDomainKey, config.trustedDomains + [host], nil) }
        }
    }

    @objc private func distrustAll(_ sender: Any?) {
        guard let window else { return }
        let alert = NSAlert()
        alert.messageText = String(localized: "Stop trusting every domain?")
        alert.informativeText = String(localized: "Links to any domain ask again before they open.")
        alert.addButton(withTitle: String(localized: "Stop Trusting All"))
        alert.addButton(withTitle: String(localized: "Cancel")).keyEquivalent = NSButton.escapeKey
        alert.beginSheetModal(for: window) { [weak self] response in
            if response == .alertFirstButtonReturn { self?.save(Config.trustedDomainKey, [], nil) }
        }
    }
}
