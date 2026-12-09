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
            let room = NSRect(origin: .zero, size: area)
            // An older save has no arrangement, only the one directory.
            guard let panes = workspace.panes,
                  let layout = rebuild(panes, in: room),
                  let tab = Tab(layout: layout)
            else {
                open(in: workspace.directory)?.title = workspace.name
                continue
            }

            tab.title = workspace.name
            tabs.append(tab)
            current = tabs.count - 1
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
            tabs.map { Workspace(name: $0.title, panes: written($0.layout)) }
        )
    }

    private func written(_ layout: Layout) -> SavedPanes {
        switch layout {
        case .pane(let session):
            .pane(session.directory)
        case .split(let axis, let first, let second, let ratio):
            .split(axis, written(first), written(second), ratio)
        }
    }

    /// Opens a shell per saved pane. A pane that will not start is skipped
    /// rather than taking the rest of the arrangement with it.
    private func rebuild(_ saved: SavedPanes, in rect: NSRect) -> Layout? {
        switch saved {
        case .pane(let directory):
            return spawn(in: rect, at: directory).map { Layout.pane($0) }
        case .split(let axis, let first, let second, let ratio):
            let ratio = ratio ?? 0.5
            let halves = axis.halves(of: rect, at: ratio)
            guard let left = rebuild(first, in: halves.first) else {
                return rebuild(second, in: halves.second)
            }
            guard let right = rebuild(second, in: halves.second) else { return left }
            return .split(axis, left, right, ratio)
        }
    }

    @discardableResult
    func open(in directory: String? = nil) -> Tab? {
        let room = NSRect(origin: .zero, size: area)
        guard let session = spawn(in: room, at: directory) else { return nil }

        tabs.append(Tab(session: session))
        current = tabs.count - 1
        remember()
        onChange?()
        return tabs.last
    }

    /// Divides the pane in front, giving the new shell half of its room and
    /// the directory it was standing in.
    func divide(along axis: Axis) {
        guard let tab else { return }

        let room = divided.first { $0.session === tab.focus }?.rect
            ?? NSRect(origin: .zero, size: area)
        let half = axis.halves(of: room, at: 0.5).second
        // Below a certain size a shell has nowhere to print.
        guard half.width >= 140, half.height >= 56 else { return }

        guard let fresh = spawn(in: half, at: tab.focus.directory) else { return }

        tab.divide(along: axis, with: fresh)
        fit(area)
        onChange?()
    }

    /// The lines between the panes of the tab in front.
    var dividers: [Divider] {
        tab?.layout.dividers(in: NSRect(origin: .zero, size: area)) ?? []
    }

    /// Moves one of those lines, which resizes the panes either side of it.
    func resize(_ divider: Int, to ratio: CGFloat) {
        guard let tab else { return }

        tab.resize(divider, to: ratio)
        fit(area)
        remember()
        onChange?()
    }

    /// Hands the keyboard to the nearest pane that way.
    func move(_ direction: Direction) {
        guard let tab, let from = divided.first(where: { $0.session === tab.focus })?.rect else {
            return
        }

        let reachable = divided.filter { pane in
            switch direction {
            case .left: pane.rect.midX < from.midX
            case .right: pane.rect.midX > from.midX
            case .up: pane.rect.midY > from.midY
            case .down: pane.rect.midY < from.midY
            }
        }
        let nearest = reachable.min {
            hypot($0.rect.midX - from.midX, $0.rect.midY - from.midY)
                < hypot($1.rect.midX - from.midX, $1.rect.midY - from.midY)
        }

        guard let nearest else { return }
        tab.focus(nearest.session)
        onChange?()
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

    private func spawn(in rect: NSRect, at directory: String?) -> TerminalSession? {
        // A directory that is gone takes the shell down with it, so a shell
        // that cannot be put there starts at home instead.
        let standing = directory.flatMap {
            FileManager.default.fileExists(atPath: $0) ? $0 : nil
        }

        guard let session = try? TerminalSession(metrics: metrics(of: rect), directory: standing)
        else {
            return nil
        }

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
