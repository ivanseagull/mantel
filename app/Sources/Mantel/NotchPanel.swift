import AppKit

enum IslandState {
    case resting
    /// Wide enough to say what is running, still thin enough to ignore.
    case peek
    case open
}

/// A panel that sits over the menu bar and does not steal focus from whatever
/// the person is actually working in. It stays the size of the open island and
/// lets the layer inside do the growing.
final class NotchPanel: NSPanel {
    /// The room the panes divide between them.
    private(set) var area: NSSize
    private let island: IslandView

    init(screen: NSScreen, notch: Notch) {
        // The notch eats the top of the island, so the grid is sized to what
        // is left under it.
        area = notch.screenSize
        island = IslandView(notch: notch)

        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        // One step above the status bar puts the island over the menu bar.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

        contentView = island
        settle(on: screen, notch: notch)
    }

    var onInput: ((String) -> Void)? {
        get { island.onInput }
        set { island.onInput = newValue }
    }

    var onFocus: ((Int) -> Void)? {
        get { island.onFocus }
        set { island.onFocus = newValue }
    }

    var onScroll: ((Int, Int32) -> Void)? {
        get { island.onScroll }
        set { island.onScroll = newValue }
    }

    var onCommand: ((IslandCommand) -> Void)? {
        get { island.onCommand }
        set { island.onCommand = newValue }
    }

    var onSelect: ((Int, (row: UInt16, column: UInt16), (row: UInt16, column: UInt16)) -> Void)? {
        get { island.onSelect }
        set { island.onSelect = newValue }
    }

    var onClearSelection: (() -> Void)? {
        get { island.onClearSelection }
        set { island.onClearSelection = newValue }
    }

    var onCopy: (() -> Void)? {
        get { island.onCopy }
        set { island.onCopy = newValue }
    }

    func show(_ panes: [Pane], _ dividers: [Divider]) {
        island.show(panes, dividers)
    }

    var onResize: ((Int, CGFloat) -> Void)? {
        get { island.onResize }
        set { island.onResize = newValue }
    }

    func show(tabs names: [String], current: Int) {
        island.show(tabs: names, current: current)
    }

    var onSelectTab: ((Int) -> Void)? {
        get { island.onSelectTab }
        set { island.onSelectTab = newValue }
    }

    var onOpenTab: (() -> Void)? {
        get { island.onOpenTab }
        set { island.onOpenTab = newValue }
    }

    var onRenameTab: ((Int, String) -> Void)? {
        get { island.onRenameTab }
        set { island.onRenameTab = newValue }
    }

    func show(_ pill: Pill) {
        island.show(pill)
    }

    func report(_ reporting: Bool) {
        island.report(reporting)
    }

    func suspend(_ suspended: Bool) {
        island.suspend(suspended)
    }

    func toggle() {
        island.toggle()
    }

    /// Taking the keyboard means taking activation, since only the active app
    /// owns a key window.
    func focus() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(island)
    }

    func release() {
        NSApp.deactivate()
    }

    override func resignKey() {
        super.resignKey()
        // The menu bar takes the keyboard back whenever the pointer nears the
        // top of the screen, so losing it is not a reason to close anything.
        island.reconsider()
    }

    // A borderless panel refuses keys by default, and the console will need them.
    override var canBecomeKey: Bool { true }

    /// The system blurs what shows through the island, once it is on screen.
    func useBlur() {
        Backdrop.blur(self, radius: Settings.shared.blurs ? Int(Settings.shared.blurRadius) : 0)
    }

    func settle(on screen: NSScreen, notch: Notch) {
        // Another display means another notch, and a grid of another size.
        area = notch.screenSize
        island.notch = notch

        let width = min(Notch.openSize.width, screen.frame.width)
        setFrame(
            NSRect(
                x: screen.frame.midX - width / 2,
                y: screen.frame.maxY - Notch.openSize.height,
                width: width,
                height: Notch.openSize.height
            ),
            display: true
        )
    }
}
