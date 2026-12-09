import AppKit

/// The strip of sessions along the bottom of an open island.
final class TabStrip: NSView {
    private let tabs = NSStackView()
    private let edge = CALayer()

    var onSelect: ((Int) -> Void)?
    var onOpen: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)

        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.07, alpha: 1).cgColor

        // A hairline is enough to tell the strip apart from the terminal.
        edge.backgroundColor = NSColor(white: 0.16, alpha: 1).cgColor
        layer?.addSublayer(edge)

        tabs.orientation = .horizontal
        tabs.spacing = 6
        tabs.edgeInsets = NSEdgeInsets(top: 5, left: 10, bottom: 5, right: 10)
        tabs.frame = bounds
        tabs.autoresizingMask = [.width, .height]
        addSubview(tabs)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("the strip is built in code")
    }

    override func layout() {
        super.layout()
        edge.frame = NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1)
    }

    func show(_ names: [String], current: Int) {
        tabs.arrangedSubviews.forEach { $0.removeFromSuperview() }

        for (index, name) in names.enumerated() {
            tabs.addArrangedSubview(tab(name, index: index, active: index == current))
        }
        tabs.addArrangedSubview(plus())
    }

    private func tab(_ name: String, index: Int, active: Bool) -> NSButton {
        let button = NSButton(title: "", target: self, action: #selector(selected))
        button.tag = index
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
        button.layer?.backgroundColor = active
            ? NSColor(white: 0.17, alpha: 1).cgColor
            : CGColor.clear
        button.attributedTitle = label(index: index, name: name, active: active)
        button.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return button
    }

    private func label(index: Int, name: String, active: Bool) -> NSAttributedString {
        let line = NSMutableAttributedString()
        line.append(
            title(
                "  \(index + 1)  ",
                color: NSColor(white: active ? 0.55 : 0.35, alpha: 1)
            )
        )
        line.append(
            title(
                shorten(name) + "  ",
                color: NSColor(white: active ? 0.95 : 0.6, alpha: 1)
            )
        )
        return line
    }

    // A deep directory makes for a long name, and the strip is narrow.
    private func shorten(_ name: String) -> String {
        name.count > 18 ? name.prefix(17) + "…" : name
    }

    private func plus() -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "plus", accessibilityDescription: "New session")
                ?? NSImage(),
            target: self,
            action: #selector(opened)
        )
        button.isBordered = false
        button.contentTintColor = NSColor(white: 0.45, alpha: 1)
        button.widthAnchor.constraint(equalToConstant: 24).isActive = true
        return button
    }

    private func title(_ text: String, color: NSColor) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: color,
            ]
        )
    }

    @objc private func selected(_ sender: NSButton) {
        onSelect?(sender.tag)
    }

    @objc private func opened() {
        onOpen?()
    }
}
