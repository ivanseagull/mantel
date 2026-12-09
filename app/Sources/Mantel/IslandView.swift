import AppKit

/// Draws the island as one layer so that opening and closing it is a spring on
/// the layer rather than a resize of the window, which stutters.
final class IslandView: NSView {
    private let island = CALayer()
    private let screen: ScreenView
    private var state: IslandState = .resting

    var notch: Notch {
        didSet { apply(state, animated: false) }
    }

    var onInput: ((String) -> Void)?

    init(notch: Notch, metrics: ScreenMetrics) {
        self.notch = notch
        self.screen = ScreenView(metrics: metrics)
        super.init(frame: .zero)

        wantsLayer = true
        island.backgroundColor = NSColor.black.cgColor
        // A square top, because the island hangs off the edge of the screen.
        island.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        layer?.addSublayer(island)

        // The text only exists while the island is open, so it fades with it.
        screen.alphaValue = 0
        addSubview(screen)
    }

    func show(_ contents: Screen) {
        screen.screen = contents
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("the island is built in code")
    }

    func reach(_ state: IslandState) {
        guard state != self.state else { return }
        self.state = state
        apply(state, animated: true)
    }

    override func layout() {
        super.layout()
        apply(state, animated: false)
    }

    // Only the island itself takes the pointer, the rest of the panel is a
    // hole that clicks fall through.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        return shape(for: state).contains(local) ? self : nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()

        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: shape(for: state),
                options: [.mouseEnteredAndExited, .activeAlways],
                owner: self
            )
        )
    }

    override func mouseEntered(with event: NSEvent) {
        reach(.open)
    }

    override func mouseExited(with event: NSEvent) {
        // While the island holds the keyboard it stays open, pointer or not.
        guard window?.isKeyWindow != true else { return }
        reach(.resting)
    }

    override var acceptsFirstResponder: Bool { true }

    private var panel: NotchPanel? {
        window as? NotchPanel
    }

    override func mouseDown(with event: NSEvent) {
        panel?.focus()
    }

    override func keyDown(with event: NSEvent) {
        // Escape hands the keyboard back rather than reaching the shell.
        if event.keyCode == 53 {
            panel?.release()
            return
        }

        guard let sequence = Keys.sequence(for: event) else { return }
        onInput?(sequence)
    }

    private func apply(_ state: IslandState, animated: Bool) {
        let shape = shape(for: state)

        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated {
            CATransaction.setAnimationDuration(0.32)
            CATransaction.setAnimationTimingFunction(
                CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.1, 1)
            )
        }
        island.frame = shape
        // A notch has no height to round, an open island has plenty.
        island.cornerRadius = min(26, shape.height / 3)
        CATransaction.commit()

        screen.frame = shape
        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.2 : 0
            screen.animator().alphaValue = state == .open ? 1 : 0
        }

        updateTrackingAreas()
    }

    private func shape(for state: IslandState) -> NSRect {
        let size = switch state {
        case .resting: NSSize(width: notch.width, height: notch.height)
        case .open: NSSize(width: min(Notch.openSize.width, bounds.width), height: Notch.openSize.height)
        }

        // The island hangs from the top of the panel, centred on the notch.
        return NSRect(
            x: bounds.midX - size.width / 2,
            y: bounds.maxY - size.height,
            width: size.width,
            height: size.height
        )
    }
}
