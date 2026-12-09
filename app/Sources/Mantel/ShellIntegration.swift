import AppKit

/// Loads the plugin into a session without typing anything into it, by giving
/// zsh a ZDOTDIR of our own whose files source the person's own first.
enum ShellIntegration {
    static func environment() -> [String: String] {
        guard let plugin = Bundle.main.url(forResource: "mantel", withExtension: "zsh"),
              let home = support()
        else {
            return [:]
        }

        let mine = ProcessInfo.processInfo.environment["ZDOTDIR"] ?? NSHomeDirectory()

        // zsh reads these in order, and each one is read from whatever ZDOTDIR
        // holds at that moment, so the real one is restored only at the end.
        for name in [".zshenv", ".zprofile", ".zlogin"] {
            write(forward(to: name), named: name, in: home)
        }
        write(
            """
            \(forward(to: ".zshrc"))
            source "\(plugin.path)"
            ZDOTDIR="$MANTEL_USER_ZDOTDIR"
            """,
            named: ".zshrc",
            in: home
        )

        return ["ZDOTDIR": home.path, "MANTEL_USER_ZDOTDIR": mine]
    }

    private static func forward(to name: String) -> String {
        """
        [[ -f "$MANTEL_USER_ZDOTDIR/\(name)" ]] && source "$MANTEL_USER_ZDOTDIR/\(name)"
        """
    }

    private static func support() -> URL? {
        guard let base = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            return nil
        }

        let home = base.appending(path: "Mantel/shell")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        return home
    }

    private static func write(_ text: String, named name: String, in home: URL) {
        try? (text + "\n").write(to: home.appending(path: name), atomically: true, encoding: .utf8)
    }
}
