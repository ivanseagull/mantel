import AppKit

/// Draws the island as one layer so that opening and closing it is a spring on
/// the layer rather than a resize of the window, which stutters.
final class IslandView: NSView {
    private let island = CALayer()
    private let dividers = CAShapeLayer()
    private let pill = PillLayer()
    private let settings = NSButton()
    private let strip = TabStrip()
    private var state: IslandState = .resting
    private var hovering = false
    private var pinned = false
    private var wheel: CGFloat = 0
    private var coasting = false
    private var panes: [Pane] = []
    private var bars: [Divider] = []
    private var views: [ScreenView] = []
    private var dragFrom: (row: UInt16, column: UInt16)?
    private var dragging: Int?
    private var moving: Divider?
    private var reporting = false
    private var settling = false
    private var suspended = false
    private var pointer: Timer?
    private var shortcuts: Any?

    var notch: Notch {
        didSet { apply(state, animated: false) }
    }

    var onInput: ((String) -> Void)?
    /// The pane a wheel, a drag or a click landed in comes with the event,
    /// since the island draws several of them at once.
    var onScroll: ((Int, Int32) -> Void)?
    var onFocus: ((Int) -> Void)?
    var onResize: ((Int, CGFloat) -> Void)?
    var onCommand: ((IslandCommand) -> Void)?
    var onSelect: ((Int, (row: UInt16, column: UInt16), (row: UInt16, column: UInt16)) -> Void)?
    var onClearSelection: (() -> Void)?
    var onCopy: (() -> Void)?

    init(notch: Notch) {
        self.notch = notch
        super.init(frame: .zero)

        wantsLayer = true
        island.backgroundColor = NSColor.black.cgColor
        // A square top, because the island hangs off the edge of the screen.
        island.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        // Everything inside is cut off by the island, which is what lets the
        // pill slide out of sight under the notch.
        island.masksToBounds = true
        island.addSublayer(pill)
        layer?.addSublayer(island)

        // Over the island and under the panes, which is where the gaps are.
        dividers.fillColor = NSColor(white: 1, alpha: 0.14).cgColor
        layer?.addSublayer(dividers)

        // The header strip beside the camera is the only room the island has
        // for controls.
        settings.image = NSImage(
            systemSymbolName: "gearshape",
            accessibilityDescription: "Settings"
        )
        settings.isBordered = false
        settings.contentTintColor = NSColor(white: 0.65, alpha: 1)
        settings.action = #selector(IslandController.openSettings)
        settings.alphaValue = 0
        addSubview(settings)

        strip.alphaValue = 0
        addSubview(strip)
    }

    func show(_ panes: [Pane], _ dividers: [Divider]) {
        self.panes = panes
        bars = dividers

        // One view per pane, kept around between redraws.
        while views.count < panes.count {
            let view = ScreenView(metrics: panes[views.count].metrics)
            // A pane too small for its own text keeps it to itself.
            view.clipsToBounds = true
            view.alphaValue = 0
            addSubview(view)
            views.append(view)
        }
        while views.count > panes.count {
            views.removeLast().removeFromSuperview()
        }

        for (view, pane) in zip(views, panes) {
            view.metrics = pane.metrics
            view.screen = pane.screen
            view.alphaValue = alpha(of: pane)
        }
        place()
    }

    func show(tabs names: [String], current: Int) {
        strip.show(names, current: current)
    }

    var onSelectTab: ((Int) -> Void)? {
        get { strip.onSelect }
        set { strip.onSelect = newValue }
    }

    var onOpenTab: (() -> Void)? {
        get { strip.onOpen }
        set { strip.onOpen = newValue }
    }

    var onRenameTab: ((Int, String) -> Void)? {
        get { strip.onRename }
        set { strip.onRename = newValue }
    }

    func show(_ status: Pill) {
        pill.show(status)
    }

    /// Opens the island without a pointer, or closes one opened that way.
    func toggle() {
        pinned.toggle()
        settle()
    }

    /// Holds the island shut, for as long as a dialog is on screen. Fighting
    /// a modal window over the order of windows never ends well.
    func suspend(_ suspended: Bool) {
        self.suspended = suspended
        pinned = false
        hovering = false
        settle()
    }

    /// Rechecks where the pointer is, for when something outside the island
    /// changed and the state may no longer hold.
    func reconsider() {
        pinned = false
        follow()
        settle()
    }

    /// True while the shell has something worth saying.
    func report(_ reporting: Bool) {
        self.reporting = reporting
        settle()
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

    // The pointer wins over the shell, and resting is what is left.
    func settle() {
        let next: IslandState = if suspended {
            .resting
        } else if hovering || pinned {
            .open
        } else if reporting {
            .peek
        } else {
            .resting
        }

        // Handing the keyboard back makes the panel resign, which lands right
        // back here, so the state moves first and reentry stops at the guard.
        guard next != state, !settling else { return }
        settling = true
        defer { settling = false }

        let previous = state
        reach(next)

        if next == .open {
            panel?.focus()
        } else if previous == .open {
            panel?.release()
        }
    }

    override func layout() {
        super.layout()
        apply(state, animated: false)
    }

    // Only the island itself takes the pointer, the rest of the panel is a
    // hole that clicks fall through.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = convert(point, from: superview)
        guard shape(for: state).contains(local) else { return nil }

        // Inside the island the buttons come first.
        return super.hitTest(point)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        settings.target = NSApp.delegate
        pointer?.invalidate()
        guard window != nil else { return }

        // Command combinations are handed to the active app, and hovering
        // does not make this one active, so they are caught before AppKit
        // gets to sort them out.
        if shortcuts == nil {
            shortcuts = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
                self?.shortcut(event) == true ? nil : event
            }
        }

        // The menu bar swallows mouse events near the top of the screen, so
        // the pointer is asked where it is instead of waiting to be told.
        pointer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.follow() }
        }
    }

    private func follow() {
        guard let window, !suspended else { return }

        let local = convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
        // A closed island is a thin strip and nobody aims at it precisely, an
        // open one keeps a margin so the edge does not flicker.
        let slack: CGFloat = state == .resting ? 6 : 12
        let inside = shape(for: state).insetBy(dx: -slack, dy: -slack).contains(local)
        guard inside != hovering else { return }

        hovering = inside
        settle()
    }

    override var acceptsFirstResponder: Bool { true }

    private var panel: NotchPanel? {
        window as? NotchPanel
    }

    override func mouseDown(with event: NSEvent) {
        guard state == .open else { return }

        // A divider is thin, so it is asked about before the panes it parts.
        if let divider = divider(under: event) {
            moving = divider
            return
        }

        guard let index = pane(under: event) else { return }
        onFocus?(index)
        dragging = index
        dragFrom = cell(of: index, at: event)
        onClearSelection?()
    }

    override func mouseDragged(with event: NSEvent) {
        if let divider = moving {
            let local = convert(event.locationInWindow, from: nil)
            let room = divider.room.offsetBy(dx: area.minX, dy: area.minY)
            onResize?(divider.index, divider.axis.ratio(of: room, at: local))
            return
        }

        guard let from = dragFrom, let index = dragging, let to = cell(of: index, at: event) else {
            return
        }

        onSelect?(index, from, to)
    }

    override func mouseUp(with event: NSEvent) {
        dragFrom = nil
        dragging = nil
        moving = nil
    }

    /// Which divider the pointer has hold of, with a little room either side.
    private func divider(under event: NSEvent) -> Divider? {
        let local = convert(event.locationInWindow, from: nil)

        return bars.first {
            $0.bar
                .offsetBy(dx: area.minX, dy: area.minY)
                .insetBy(dx: -Layout.grab, dy: -Layout.grab)
                .contains(local)
        }
    }

    // The pointer says what it is over, which is the only hint that a line
    // between two panes can be taken hold of at all.
    override func resetCursorRects() {
        super.resetCursorRects()
        guard state == .open else { return }

        for divider in bars {
            addCursorRect(
                divider.bar
                    .offsetBy(dx: area.minX, dy: area.minY)
                    .insetBy(dx: -Layout.grab, dy: -Layout.grab),
                cursor: divider.axis == .across ? .resizeLeftRight : .resizeUpDown
            )
        }
    }

    /// Which pane the pointer is over, if it is over one at all.
    private func pane(under event: NSEvent) -> Int? {
        let local = convert(event.locationInWindow, from: nil)
        return views.firstIndex { $0.frame.contains(local) }
    }

    private func cell(of index: Int, at event: NSEvent) -> (row: UInt16, column: UInt16)? {
        guard views.indices.contains(index) else { return nil }

        let view = views[index]
        return view.cell(at: view.convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        guard state == .open, let index = pane(under: event) else { return }

        if event.phase == .began {
            coasting = false
        }
        // Momentum keeps arriving after a flick, and it should not drag the
        // view back up once the person has started typing.
        if coasting, event.momentumPhase != [] {
            return
        }

        // A trackpad reports fractions of a line, so they are collected until
        // they add up to one.
        wheel += event.hasPreciseScrollingDeltas
            ? event.scrollingDeltaY / views[index].metrics.lineHeight
            : event.scrollingDeltaY

        let lines = wheel.rounded(.towardZero)
        guard lines != 0 else { return }
        wheel -= lines
        onScroll?(index, Int32(lines))
    }

    override func rightMouseDown(with event: NSEvent) {
        NSMenu.popUpContextMenu(
            IslandMenu.make(settings: NSApp.delegate),
            with: event,
            for: self
        )
    }

    override func keyDown(with event: NSEvent) {
        // Escape hands the keyboard back rather than reaching the shell.
        if event.keyCode == Keys.Code.escape {
            pinned = false
            settle()
            return
        }

        // Command belongs to the app, and arrives through key equivalents.
        if event.modifierFlags.contains(.command) {
            return
        }

        guard let sequence = Keys.sequence(for: event) else { return }

        coasting = true
        wheel = 0
        onInput?(sequence)
    }

    private func shortcut(_ event: NSEvent) -> Bool {
        guard state == .open, event.modifierFlags.contains(.command) else { return false }

        switch event.keyCode {
        case Keys.Code.q:
            NSApp.terminate(nil)
        case Keys.Code.c:
            onCopy?()
        case Keys.Code.v:
            paste()
        case Keys.Code.t:
            onCommand?(.openSession)
        case Keys.Code.w:
            onCommand?(.closeSession)
        case Keys.Code.d:
            // The same key divides both ways, shift picks which.
            onCommand?(.split(event.modifierFlags.contains(.shift) ? .down : .across))
        case Keys.Code.left where event.modifierFlags.contains(.option):
            onCommand?(.focusPane(.left))
        case Keys.Code.right where event.modifierFlags.contains(.option):
            onCommand?(.focusPane(.right))
        case Keys.Code.up where event.modifierFlags.contains(.option):
            onCommand?(.focusPane(.up))
        case Keys.Code.down where event.modifierFlags.contains(.option):
            onCommand?(.focusPane(.down))
        case let code where Keys.Code.digits.contains(code):
            onCommand?(.selectSession(Keys.Code.digits.firstIndex(of: code) ?? 0))
        default:
            return false
        }

        return true
    }

    private func paste() {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }

        // A shell reads a carriage return as the enter key, a newline as a
        // line of its own.
        onInput?(text.replacingOccurrences(of: "\n", with: "\r"))
    }

    private func apply(_ state: IslandState, animated: Bool) {
        let shape = shape(for: state)
        // Only an open island is see through. A resting one stands in for the
        // notch, and a hole in the screen is not translucent.
        let opacity = state == .open ? Settings.shared.opacity : 1
        strip.use(opacity: opacity)

        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        if animated {
            CATransaction.setAnimationDuration(0.32)
            CATransaction.setAnimationTimingFunction(
                CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.1, 1)
            )
        }
        island.frame = shape
        island.backgroundColor = NSColor.black.withAlphaComponent(opacity).cgColor
        // A notch has no height to round, an open island has plenty.
        island.cornerRadius = min(26, shape.height / 3)
        // The pill keeps its width and stays centred on the island, so the
        // halves can travel into the notch instead of being clipped away.
        pill.position = CGPoint(x: shape.width / 2, y: shape.height / 2)
        // An open island shows the shell itself, and has no use for the pill.
        pill.opacity = state == .open ? 0 : 1
        // Inside the transaction as well, so every piece moves as one.
        pill.place(height: shape.height, notchWidth: notch.width, open: state == .peek)
        dividers.opacity = state == .open ? 1 : 0
        CATransaction.commit()

        // The terminal sits between the camera above and the sessions below.
        strip.frame = NSRect(
            x: shape.minX,
            y: shape.minY,
            width: shape.width,
            height: Notch.tabsHeight
        )
        place()

        let side: CGFloat = 20
        settings.frame = NSRect(
            x: shape.maxX - side - 14,
            y: shape.maxY - notch.headerHeight + (notch.headerHeight - side) / 2,
            width: side,
            height: side
        )

        NSAnimationContext.runAnimationGroup { context in
            context.duration = animated ? 0.2 : 0
            for (view, pane) in zip(views, panes) {
                view.animator().alphaValue = alpha(of: pane)
            }
            settings.animator().alphaValue = state == .open ? 1 : 0
            strip.animator().alphaValue = state == .open ? 1 : 0
        }

    }

    // AppKit turns implicit animations off on a layer it backs a view with, so
    // every move of one has to be spelled out.
    private func set(
        _ layer: CALayer?,
        _ keyPath: String,
        to value: Any,
        over duration: CFTimeInterval,
        timing: CAMediaTimingFunction
    ) {
        guard let layer else { return }

        if duration > 0 {
            let animation = CABasicAnimation(keyPath: keyPath)
            animation.fromValue = layer.presentation()?.value(forKeyPath: keyPath)
                ?? layer.value(forKeyPath: keyPath)
            animation.toValue = value
            animation.duration = duration
            animation.timingFunction = timing
            layer.add(animation, forKey: keyPath)
        }

        layer.setValue(value, forKeyPath: keyPath)
    }

    /// The room the panes divide, under the camera and over the tabs.
    private var area: NSRect {
        let shape = shape(for: state)

        return NSRect(
            x: shape.minX,
            y: shape.minY + Notch.tabsHeight,
            width: shape.width,
            height: max(shape.height - notch.headerHeight - Notch.tabsHeight, 0)
        )
    }

    private func place() {
        let area = area

        for (view, pane) in zip(views, panes) {
            view.frame = pane.rect.offsetBy(dx: area.minX, dy: area.minY)
        }

        let line = CGMutablePath()
        for divider in bars {
            line.addRect(divider.bar.offsetBy(dx: area.minX, dy: area.minY))
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dividers.path = line
        CATransaction.commit()
        window?.invalidateCursorRects(for: self)
    }

    /// A pane without the keyboard is dimmed rather than hidden.
    private func alpha(of pane: Pane) -> CGFloat {
        guard state == .open else { return 0 }

        return pane.focused ? 1 : 0.5
    }

    private func shape(for state: IslandState) -> NSRect {
        let size = switch state {
        case .resting: NSSize(width: notch.width, height: notch.height)
        case .peek: NSSize(
            width: min(notch.width + Notch.peekMargin * 2, bounds.width),
            height: notch.height
        )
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
