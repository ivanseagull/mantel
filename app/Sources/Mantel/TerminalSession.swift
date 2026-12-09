import AppKit

/// The shell behind the island: opens it, keeps reading it on a thread of its
/// own and hands finished screens to the interface.
@MainActor
final class TerminalSession {
    private let terminal: Terminal
    private let pty = DispatchQueue(label: "com.ivanseagull.mantel.pty")

    private(set) var screen: Screen
    var onChange: (() -> Void)?
    var onEvent: ((CommandEvent) -> Void)?

    init(metrics: ScreenMetrics) throws {
        terminal = try Terminal.open(columns: metrics.columns, rows: metrics.rows)
        screen = terminal.screen()
        read()
        loadPlugin()
    }

    // The marks the pill lives on come from the plugin, and asking people to
    // edit their zshrc before the app does anything would be rude.
    private func loadPlugin() {
        guard let plugin = Bundle.main.url(forResource: "mantel", withExtension: "zsh") else {
            return
        }

        write(" source \"\(plugin.path)\" && clear\n")
    }

    func fit(_ metrics: ScreenMetrics) {
        try? terminal.resize(columns: metrics.columns, rows: metrics.rows)
    }

    func scroll(_ lines: Int32) {
        terminal.scroll(lines: lines)
        screen = terminal.screen()
        onChange?()
    }

    func write(_ text: String) {
        try? terminal.write(bytes: Data(text.utf8))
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
                        events.forEach { self?.onEvent?($0) }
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
