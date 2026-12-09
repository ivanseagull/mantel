import AppKit

/// The strip of sessions along the bottom of an open island.
final class TabStrip: NSView, NSTextFieldDelegate {
    private let tabs = NSStackView()
    private let edge = CALayer()

    private var editor: NSTextField?
    private var editorBox: NSView?
    private var editing: Int?
    private var names: [String] = []

    var onSelect: ((Int) -> Void)?
    var onOpen: (() -> Void)?
    var onRename: ((Int, String) -> Void)?

    private static let plate = NSColor(white: 0.07, alpha: 1)

    /// The strip is part of the island, so it fades with it.
    func use(opacity: CGFloat) {
        layer?.backgroundColor = TabStrip.plate.withAlphaComponent(opacity).cgColor
    }

    override init(frame: NSRect) {
        super.init(frame: frame)

        wantsLayer = true
        layer?.backgroundColor = TabStrip.plate.cgColor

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
        // A rename in flight owns the strip until it is done.
        guard editing == nil else { return }

        self.names = names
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
        // Without a floor the stack squeezes a short name down to an ellipsis.
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([
            button.heightAnchor.constraint(equalToConstant: 24),
            button.widthAnchor.constraint(greaterThanOrEqualToConstant: 96),
        ])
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
        // A second click on a tab is a request to call it something else.
        if NSApp.currentEvent?.clickCount == 2 {
            rename(sender)
            return
        }

        onSelect?(sender.tag)
    }

    private func rename(_ tab: NSButton) {
        let box = NSView(frame: convert(tab.bounds, from: tab))
        box.wantsLayer = true
        box.layer?.cornerRadius = 6
        box.layer?.backgroundColor = NSColor(white: 0.24, alpha: 1).cgColor

        let font = NSFont.systemFont(ofSize: 11.5, weight: .medium)
        let line = (font.ascender - font.descender).rounded(.up)

        let field = NSTextField(string: names[safe: tab.tag] ?? "")
        // A text field draws from its top edge, so the field itself is what
        // gets centred inside the tab.
        field.frame = NSRect(
            x: 6,
            y: (box.bounds.height - line) / 2,
            width: box.bounds.width - 12,
            height: line
        )
        field.font = font
        field.alignment = .center
        field.isBordered = false
        field.drawsBackground = false
        field.textColor = .white
        field.focusRingType = .none
        field.delegate = self

        // The tab underneath would show through the rounded corners.
        tab.alphaValue = 0

        box.addSubview(field)
        addSubview(box)
        window?.makeFirstResponder(field)
        editor = field
        editorBox = box
        editing = tab.tag
    }

    func controlTextDidEndEditing(_ notification: Notification) {
        finishRenaming(with: editor?.stringValue)
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy command: Selector
    ) -> Bool {
        switch command {
        case #selector(NSResponder.insertNewline(_:)):
            finishRenaming(with: editor?.stringValue)
        case #selector(NSResponder.cancelOperation(_:)):
            finishRenaming(with: nil)
        default:
            return false
        }

        return true
    }

    private func finishRenaming(with name: String?) {
        guard let index = editing else { return }

        editing = nil
        editorBox?.removeFromSuperview()
        editorBox = nil
        editor = nil
        window?.makeFirstResponder(superview)
        show(names, current: index)

        if let name {
            onRename?(index, name)
        }
    }

    @objc private func opened() {
        onOpen?()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
