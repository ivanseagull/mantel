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
    private(set) var metrics: ScreenMetrics

    init(screen: NSScreen, notch: Notch) {
        // The notch eats the top of the island, so the grid is sized to what
        // is left under it.
        metrics = ScreenMetrics(size: notch.screenSize, fontSize: Settings.shared.fontSize)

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

        contentView = IslandView(notch: notch, metrics: metrics)
        settle(on: screen, notch: notch)
    }

    var onInput: ((String) -> Void)? {
        get { (contentView as? IslandView)?.onInput }
        set { (contentView as? IslandView)?.onInput = newValue }
    }

    var onScroll: ((Int32) -> Void)? {
        get { (contentView as? IslandView)?.onScroll }
        set { (contentView as? IslandView)?.onScroll = newValue }
    }

    var onCommand: ((IslandCommand) -> Void)? {
        get { (contentView as? IslandView)?.onCommand }
        set { (contentView as? IslandView)?.onCommand = newValue }
    }

    var onSelect: (((row: UInt16, column: UInt16), (row: UInt16, column: UInt16)) -> Void)? {
        get { (contentView as? IslandView)?.onSelect }
        set { (contentView as? IslandView)?.onSelect = newValue }
    }

    var onClearSelection: (() -> Void)? {
        get { (contentView as? IslandView)?.onClearSelection }
        set { (contentView as? IslandView)?.onClearSelection = newValue }
    }

    var onCopy: (() -> Void)? {
        get { (contentView as? IslandView)?.onCopy }
        set { (contentView as? IslandView)?.onCopy = newValue }
    }

    func show(_ contents: Screen) {
        (contentView as? IslandView)?.show(contents)
    }

    func show(tabs names: [String], current: Int) {
        (contentView as? IslandView)?.show(tabs: names, current: current)
    }

    var onSelectTab: ((Int) -> Void)? {
        get { (contentView as? IslandView)?.onSelectTab }
        set { (contentView as? IslandView)?.onSelectTab = newValue }
    }

    var onOpenTab: (() -> Void)? {
        get { (contentView as? IslandView)?.onOpenTab }
        set { (contentView as? IslandView)?.onOpenTab = newValue }
    }

    var onRenameTab: ((Int, String) -> Void)? {
        get { (contentView as? IslandView)?.onRenameTab }
        set { (contentView as? IslandView)?.onRenameTab = newValue }
    }

    func show(_ pill: Pill) {
        (contentView as? IslandView)?.show(pill)
    }

    func report(_ reporting: Bool) {
        (contentView as? IslandView)?.report(reporting)
    }

    func suspend(_ suspended: Bool) {
        (contentView as? IslandView)?.suspend(suspended)
    }

    func toggle() {
        (contentView as? IslandView)?.toggle()
    }

    /// Taking the keyboard means taking activation, since only the active app
    /// owns a key window.
    func focus() {
        NSApp.activate(ignoringOtherApps: true)
        makeKeyAndOrderFront(nil)
        makeFirstResponder(contentView)
    }

    func release() {
        NSApp.deactivate()
    }

    override func resignKey() {
        super.resignKey()
        // The menu bar takes the keyboard back whenever the pointer nears the
        // top of the screen, so losing it is not a reason to close anything.
        (contentView as? IslandView)?.reconsider()
    }

    // A borderless panel refuses keys by default, and the console will need them.
    override var canBecomeKey: Bool { true }

    func settle(on screen: NSScreen, notch: Notch) {
        // Another display means another notch, and a grid of another size.
        metrics = ScreenMetrics(size: notch.screenSize, fontSize: Settings.shared.fontSize)
        (contentView as? IslandView)?.notch = notch
        (contentView as? IslandView)?.use(metrics)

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
