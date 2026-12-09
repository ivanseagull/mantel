import AppKit

/// Every shell the island holds, and which of them is on screen.
@MainActor
final class Sessions {
    private(set) var all: [TerminalSession] = []
    private(set) var current = 0

    private var metrics: ScreenMetrics
    /// Called when the visible session changed, or its screen did.
    var onChange: (() -> Void)?
    var onEvent: ((CommandEvent) -> Void)?

    init(metrics: ScreenMetrics) {
        self.metrics = metrics
    }

    var active: TerminalSession? {
        all.indices.contains(current) ? all[current] : nil
    }

    @discardableResult
    func open() -> TerminalSession? {
        guard let session = try? TerminalSession(metrics: metrics) else { return nil }

        session.onChange = { [weak self, weak session] in
            guard let self, let session, self.active === session else { return }
            self.onChange?()
        }
        session.onEvent = { [weak self, weak session] event in
            guard let self else { return }
            // A session that died takes its tab with it.
            if case .finished = event, session?.isAlive == false {
                self.prune()
            }
            if self.active === session {
                self.onEvent?(event)
            }
            self.onChange?()
        }

        all.append(session)
        current = all.count - 1
        onChange?()
        return session
    }

    func close() {
        guard !all.isEmpty else { return }

        all.remove(at: current)
        current = min(current, all.count - 1)
        // The island is a terminal, and a terminal with no shell is nothing.
        if all.isEmpty {
            open()
        }
        onChange?()
    }

    func select(_ index: Int) {
        guard all.indices.contains(index), index != current else { return }
        current = index
        onChange?()
    }

    func fit(_ metrics: ScreenMetrics) {
        self.metrics = metrics
        all.forEach { $0.fit(metrics) }
    }

    private func prune() {
        let living = all.filter(\.isAlive)
        guard living.count != all.count else { return }

        let wasActive = active
        all = living
        current = wasActive.flatMap { was in all.firstIndex { $0 === was } }
            ?? max(all.count - 1, 0)
        if all.isEmpty {
            open()
        }
    }
}

