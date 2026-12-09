import AppKit

enum IslandState {
    case resting
    case open
}

/// A panel that sits over the menu bar and does not steal focus from whatever
/// the person is actually working in. It stays the size of the open island and
/// lets the layer inside do the growing.
final class NotchPanel: NSPanel {
    let metrics = ScreenMetrics(size: Notch.openSize)

    init(screen: NSScreen, notch: Notch) {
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

    func show(_ contents: Screen) {
        (contentView as? IslandView)?.show(contents)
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
        resignKey()
    }

    override func resignKey() {
        super.resignKey()
        (contentView as? IslandView)?.reach(.resting)
    }

    // A borderless panel refuses keys by default, and the console will need them.
    override var canBecomeKey: Bool { true }

    func settle(on screen: NSScreen, notch: Notch) {
        (contentView as? IslandView)?.notch = notch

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
