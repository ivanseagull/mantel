import AppKit

/// The shell behind the island: opens it, keeps reading it on a thread of its
/// own and hands finished screens to the interface.
@MainActor
final class TerminalSession {
    private let terminal: Terminal
    private let pty = DispatchQueue(label: "com.ivanseagull.mantel.pty")

    private(set) var screen: Screen
    /// The size of the pane this shell was given, in cells and in points.
    private(set) var metrics: ScreenMetrics

    /// Where the shell is, which is what a tab is named after.
    private(set) var place = "zsh"
    private(set) var directory: String?

    var onChange: (() -> Void)?
    var onEvent: ((CommandEvent) -> Void)?

    var isAlive: Bool {
        terminal.isAlive()
    }

    init(metrics: ScreenMetrics, directory: String? = nil) throws {
        self.metrics = metrics
        self.directory = directory
        terminal = try Terminal.open(
            columns: metrics.columns,
            rows: metrics.rows,
            environment: ShellIntegration.environment(),
            directory: directory
        )
        screen = terminal.screen()
        read()
    }

    func fit(_ metrics: ScreenMetrics) {
        let grid = (metrics.columns, metrics.rows) != (self.metrics.columns, self.metrics.rows)
        self.metrics = metrics

        // Dragging a divider moves the edge by fractions of a cell, and a
        // shell redrawing itself for every one of them is a mess.
        guard grid else { return }
        try? terminal.resize(columns: metrics.columns, rows: metrics.rows)
    }

    func select(from: (row: UInt16, column: UInt16), to: (row: UInt16, column: UInt16)) {
        terminal.selectFrom(row: from.row, column: from.column)
        terminal.selectTo(row: to.row, column: to.column)
        refresh()
    }

    func clearSelection() {
        terminal.clearSelection()
        refresh()
    }

    var selection: String? {
        terminal.selection()
    }

    private func refresh() {
        screen = terminal.screen()
        onChange?()
    }

    func scroll(_ lines: Int32) {
        terminal.scroll(lines: lines)
        refresh()
    }

    func write(_ text: String) {
        try? terminal.write(bytes: Data(text.utf8))
    }

    private func rename(after event: CommandEvent) {
        switch event {
        case .directoryChanged(let path):
            directory = path
            // Home is where a shell starts, and it is called ~ everywhere else.
            place = path == NSHomeDirectory()
                ? "~"
                : URL(fileURLWithPath: path).lastPathComponent
        case .titleChanged(let title):
            // A title only wins while the shell has not said where it is, as
            // that is how an ssh session names itself.
            if place == "zsh", !title.isEmpty {
                place = title
            }
        default:
            break
        }
    }

    private func read() {
        let terminal = terminal

        pty.async {
            var drawn = UInt64.max

            while terminal.isAlive() {
                // A poll holds the terminal for as long as it waits, and
                // typing has to wait behind it, so the wait stays short.
                let events = terminal.poll(timeoutMs: 8)

                if !events.isEmpty {
                    Task { @MainActor [weak self] in
                        for event in events {
                            self?.rename(after: event)
                            self?.onEvent?(event)
                        }
                    }
                }

                let revision = terminal.revision()
                guard revision != drawn else { continue }
                drawn = revision

                let screen = terminal.screen()
                Task { @MainActor [weak self] in
                    self?.screen = screen
                    self?.onChange?()
                }
            }
        }
    }
}
