import AppKit
import Carbon.HIToolbox

/// Keeps the island glued to the notch, through every screen change.
@MainActor
final class IslandController: NSObject, NSApplicationDelegate {
    private var panel: NotchPanel?
    private var sessions: Sessions?
    private var pill = Pill()
    private var statusItem: NSStatusItem?
    private var hotkey: Hotkey?
    private let settings = SettingsWindow()
    private var ticker: Timer?
    private var fade: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        place()
        addStatusItem()

        // A changed font or shortcut has to reach a running island.
        Settings.shared.onChange = { [weak self] in
            self?.place()
            self?.registerHotkey()
        }

        registerHotkey()
        checkForUpdatesInBackground()

        // Plugging in a display, changing resolution or opening the lid all
        // move the notch out from under the panel.
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screensChanged),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }


    @objc func openSettings() {
        settings.show()
    }

    @objc func checkForUpdates() {
        Task {
            let release = await Updates.check()

            panel?.suspend(true)
            defer { panel?.suspend(false) }

            if let release {
                Updates.offer(release)
            } else {
                Updates.tellUpToDate()
            }
        }
    }

    // A quiet look once a day, and only if it was not turned off.
    private func checkForUpdatesInBackground() {
        guard Settings.shared.checksForUpdates else { return }

        let day: TimeInterval = 60 * 60 * 24
        if let checked = Settings.shared.checkedAt, Date().timeIntervalSince(checked) < day {
            return
        }

        Task {
            Settings.shared.checkedAt = Date()
            guard let release = await Updates.check() else { return }

            panel?.suspend(true)
            defer { panel?.suspend(false) }
            Updates.offer(release)
        }
    }

    private func registerHotkey() {
        let shortcut = Settings.shared.hotkey
        hotkey = Hotkey(keyCode: shortcut.keyCode, modifiers: shortcut.modifiers) { [weak self] in
            Task { @MainActor in self?.panel?.toggle() }
        }
    }

    @objc private func screensChanged() {
        place()
    }

    // An app with no dock icon and no menu bar of its own needs somewhere to
    // be quit from.
    private func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let symbol = NSImage(systemSymbolName: "terminal", accessibilityDescription: "Mantel")
        item.button?.image = symbol
        // A missing symbol would leave an invisible button behind.
        if symbol == nil {
            item.button?.title = "Mantel"
        }
        // A crowded menu bar can park this behind the camera, which is why the
        // island carries the same menu itself.
        item.menu = IslandMenu.make(settings: self)

        statusItem = item
    }

    private func place() {
        guard let screen = NSScreen.withNotch ?? NSScreen.main else { return }
        let notch = Notch(screen: screen)

        if let panel {
            panel.settle(on: screen, notch: notch)
            sessions?.fit(panel.area)
        } else {
            let panel = NotchPanel(screen: screen, notch: notch)
            panel.orderFrontRegardless()
            self.panel = panel
            open(in: panel)
        }

        // A window only has a number once it has been ordered in, so the blur
        // is asked for after the panel is on screen rather than in its init.
        panel?.useBlur()
    }

    private func took(_ event: CommandEvent) {
        switch event {
        case .commandLine(let text):
            pill.command = text
        case .started:
            pill.outcome = .running
            pill.startedAt = Date()
            show(forAWhile: false)
        case .finished(let exit, let tookMs):
            pill.took = Double(tookMs) / 1000
            pill.outcome = switch exit {
            case 0: .ok
            case .some(let code): .failed(code)
            case nil: .stopped
            }
            show(forAWhile: true)
        default:
            break
        }

        panel?.show(pill)
    }

    /// A running command keeps the pill up and ticking, a finished one leaves
    /// it on screen just long enough to be read.
    private func show(forAWhile: Bool) {
        panel?.report(true)
        fade?.cancel()
        ticker?.invalidate()

        if forAWhile {
            fade = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2.5))
                guard !Task.isCancelled else { return }
                self?.panel?.report(false)
            }
            return
        }

        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.pill.isRunning else { return }
                self.panel?.show(self.pill)
            }
        }
    }

    private func open(in panel: NotchPanel) {
        let sessions = Sessions(area: panel.area)

        sessions.onChange = { [weak panel, weak sessions] in
            guard let panel, let sessions else { return }

            panel.show(tabs: sessions.names, current: sessions.current)
            panel.show(sessions.panes, sessions.dividers)
        }
        sessions.onEvent = { [weak self] event in
            self?.took(event)
        }

        panel.onInput = { [weak sessions] keys in
            sessions?.active?.write(keys)
        }
        panel.onScroll = { [weak sessions] pane, lines in
            sessions?.pane(pane)?.scroll(lines)
        }
        panel.onFocus = { [weak sessions] pane in
            sessions?.focus(pane)
        }
        panel.onResize = { [weak sessions] divider, ratio in
            sessions?.resize(divider, to: ratio)
        }
        panel.onSelect = { [weak sessions] pane, from, to in
            sessions?.pane(pane)?.select(from: from, to: to)
        }
        panel.onClearSelection = { [weak sessions] in
            sessions?.active?.clearSelection()
        }
        panel.onCopy = { [weak sessions] in
            guard let text = sessions?.active?.selection else { return }

            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
        panel.onSelectTab = { [weak sessions] index in
            sessions?.select(index)
        }
        panel.onOpenTab = { [weak sessions] in
            sessions?.open()
        }
        panel.onRenameTab = { [weak sessions] index, name in
            sessions?.rename(index, to: name)
        }
        panel.onCommand = { [weak sessions] command in
            switch command {
            case .openSession: sessions?.open()
            case .closeSession: sessions?.close()
            case .selectSession(let index): sessions?.select(index)
            case .split(let axis): sessions?.divide(along: axis)
            case .focusPane(let direction): sessions?.move(direction)
            }
        }

        sessions.restore()
        self.sessions = sessions
    }
}

extension NSScreen {
    static var withNotch: NSScreen? {
        screens.first { $0.safeAreaInsets.top > 0 }
    }
}
