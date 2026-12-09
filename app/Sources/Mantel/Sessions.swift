import AppKit

/// Every shell the island holds, grouped into tabs, and which pane of which
/// tab has the keyboard.
@MainActor
final class Sessions {
    private(set) var tabs: [Tab] = []
    private(set) var current = 0

    /// The room the island leaves for the terminal, which the panes divide.
    private var area: NSSize
    /// Called when the visible pane changed, or its screen did.
    var onChange: (() -> Void)?
    var onEvent: ((CommandEvent) -> Void)?

    init(area: NSSize) {
        self.area = area
    }

    var tab: Tab? {
        tabs.indices.contains(current) ? tabs[current] : nil
    }

    var active: TerminalSession? {
        tab?.focus
    }

    var names: [String] {
        tabs.map(\.name)
    }

    /// The panes of the tab in front, as the island should draw them.
    var panes: [Pane] {
        divided.map { pane in
            Pane(
                rect: pane.rect,
                screen: pane.session.screen,
                metrics: pane.session.metrics,
                focused: pane.session === active
            )
        }
    }

    func pane(_ index: Int) -> TerminalSession? {
        let panes = divided
        return panes.indices.contains(index) ? panes[index].session : nil
    }

    func focus(_ index: Int) {
        guard let tab, let session = pane(index), session !== tab.focus else { return }

        tab.focus(session)
        onChange?()
    }

    /// Opens one tab per saved workspace, or a single empty one.
    func restore() {
        let saved = Workspaces.load()
        guard !saved.isEmpty else {
            open()
            return
        }

        for workspace in saved {
            let tab = open()
            tab?.title = workspace.name
            if let directory = workspace.directory, directory != NSHomeDirectory() {
                // A fresh shell starts at home, so it is walked where it was.
                tab?.focus.write("cd \"\(directory)\" && clear\r")
            }
        }
        select(0)
    }

    func rename(_ index: Int, to title: String) {
        guard tabs.indices.contains(index) else { return }

        let trimmed = title.trimmingCharacters(in: .whitespaces)
        tabs[index].title = trimmed.isEmpty ? nil : trimmed
        remember()
        onChange?()
    }

    func remember() {
        Workspaces.save(
            tabs.map { Workspace(name: $0.title, directory: $0.focus.directory) }
        )
    }

    @discardableResult
    func open() -> Tab? {
        guard let session = spawn(in: NSRect(origin: .zero, size: area)) else { return nil }

        tabs.append(Tab(session: session))
        current = tabs.count - 1
        remember()
        onChange?()
        return tabs.last
    }

    /// Closes the pane in front, and the tab with it if it was the last one.
    func close() {
        guard let tab else { return }

        if !tab.remove(tab.focus) {
            tabs.remove(at: current)
            current = min(current, tabs.count - 1)
        }
        // The island is a terminal, and a terminal with no shell is nothing.
        if tabs.isEmpty {
            open()
        }
        fit(area)
        remember()
        onChange?()
    }

    func select(_ index: Int) {
        guard tabs.indices.contains(index), index != current else { return }

        current = index
        onChange?()
    }

    func fit(_ area: NSSize) {
        self.area = area

        for tab in tabs {
            for pane in tab.layout.panes(in: NSRect(origin: .zero, size: area)) {
                pane.session.fit(metrics(of: pane.rect))
            }
        }
    }

    private var divided: [(session: TerminalSession, rect: NSRect)] {
        tab?.layout.panes(in: NSRect(origin: .zero, size: area)) ?? []
    }

    private func metrics(of rect: NSRect) -> ScreenMetrics {
        ScreenMetrics(size: rect.size, fontSize: Settings.shared.fontSize)
    }

    private func spawn(in rect: NSRect) -> TerminalSession? {
        guard let session = try? TerminalSession(metrics: metrics(of: rect)) else { return nil }

        session.onChange = { [weak self, weak session] in
            guard let self, let session, self.tab?.layout.holds(session) == true else { return }
            self.onChange?()
        }
        session.onEvent = { [weak self, weak session] event in
            guard let self else { return }
            // A shell that died takes its pane with it.
            if case .finished = event, session?.isAlive == false {
                self.prune()
            }
            if self.active === session {
                self.onEvent?(event)
            }
            // A session that moved is a workspace that moved.
            if case .directoryChanged = event {
                self.remember()
            }
            self.onChange?()
        }

        return session
    }

    private func prune() {
        var buried = false

        for tab in tabs {
            for dead in tab.sessions where !dead.isAlive {
                buried = true
                // A tab with nothing alive left in it goes as well.
                if !tab.remove(dead) {
                    tabs.removeAll { $0 === tab }
                }
            }
        }

        guard buried else { return }

        current = min(current, max(tabs.count - 1, 0))
        if tabs.isEmpty {
            open()
        }
        fit(area)
    }
}
