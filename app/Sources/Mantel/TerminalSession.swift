import AppKit

/// The shell behind the island: opens it, keeps reading it on a thread of its
/// own and hands finished screens to the interface.
@MainActor
final class TerminalSession {
    private let terminal: Terminal
    private let pty = DispatchQueue(label: "com.ivanseagull.mantel.pty")

    private(set) var screen: Screen
    var onChange: (() -> Void)?

    init(metrics: ScreenMetrics) throws {
        terminal = try Terminal.open(columns: metrics.columns, rows: metrics.rows)
        screen = terminal.screen()
        read()
    }

    func write(_ text: String) {
        try? terminal.write(bytes: Data(text.utf8))
    }

    private func read() {
        let terminal = terminal

        pty.async {
            var drawn = UInt64.max

            while terminal.isAlive() {
                // A poll blocks until the shell says something, so this loop
                // costs nothing while nothing happens.
                _ = terminal.poll(timeoutMs: 50)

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
